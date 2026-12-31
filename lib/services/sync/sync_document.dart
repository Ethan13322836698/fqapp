import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

import '../../models/backup_extras.dart';

/// Deterministic JSON is shared by integrity checks and local change detection.
String syncJson(Object? value) => jsonEncode(_sorted(value));
Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((e) => e.toString()).toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return value.map(_sorted).toList();
  return value;
}

const syncMaxBytes = 32 * 1024 * 1024;
final syncActorPattern = RegExp(r'^[a-f0-9]{32}$');
final syncSlotPattern = RegExp(r'^([a-f0-9]{32})\.([ab])\.json$');

/// Only concurrent novel progress is ordered by reading time. Legacy
/// journals may have used the time of the next manual sync as the wall clock.
/// Untimed reads sort before dated ones. Other domains and deletions keep wall.
int? bookProgressTime(String key, Map<String, dynamic>? value) {
  if (value == null || !key.startsWith('h|book|')) return null;
  final time = value['time'] ?? 0;
  if (time is! int || time < 0 || time > 8640000000000000) {
    throw const FormatException('同步阅读时间无效');
  }
  return time;
}

// Keep the original writer of an unchanged shelf field across subsequent
// captures. Missing stamps (including v1 peers) default to the row itself.
typedef _Stamp = ({String actor, int counter, int wall});

class SyncVersion {
  SyncVersion(this.actor, this.counter, this.wall, this.seen, this.value);
  final String actor;
  final int counter, wall;
  final Map<String, int> seen;
  final Map<String, dynamic>? value;
  _Stamp? _edit, _status;
  int? _refreshWall;
  _Stamp get _stamp =>
      (actor: actor, counter: counter, wall: _refreshWall ?? wall);
  _Stamp get _editStamp => _edit ?? _stamp;
  _Stamp get _statusStamp => _status ?? _stamp;
  String get dot => '$actor:$counter';
  bool observes(SyncVersion other) => (seen[other.actor] ?? 0) >= other.counter;
  Map<String, dynamic> toJson() => {
    'actor': actor,
    'counter': counter,
    'wall': wall,
    'seen': seen,
    'value': value,
  };
  factory SyncVersion.fromJson(Map<String, dynamic> raw) {
    final actor = raw['actor'];
    final counter = raw['counter'], wall = raw['wall'];
    if (actor is! String ||
        !syncActorPattern.hasMatch(actor) ||
        counter is! int ||
        counter < 1 ||
        counter > 9007199254740991 ||
        wall is! int ||
        wall < 0 ||
        wall > 8640000000000000) {
      throw const FormatException('同步记录版本无效');
    }
    final seen = _vector(raw['seen']);
    if ((seen[actor] ?? 0) >= counter) {
      throw const FormatException('同步记录因果版本无效');
    }
    final value = raw['value'];
    if (value != null && value is! Map) {
      throw const FormatException('同步记录内容无效');
    }
    return SyncVersion(
      actor,
      counter,
      wall,
      seen,
      value == null ? null : Map<String, dynamic>.from(value as Map),
    );
  }
}

Map<String, int> _vector(Object? raw) {
  if (raw is! Map || raw.length > 64) {
    throw const FormatException('同步设备版本无效或设备过多');
  }
  final result = <String, int>{};
  for (final e in raw.entries) {
    if (e.key is! String ||
        !syncActorPattern.hasMatch(e.key as String) ||
        e.value is! int ||
        (e.value as int) < 0 ||
        (e.value as int) > 9007199254740991) {
      throw const FormatException('同步设备版本无效');
    }
    result[e.key as String] = e.value as int;
  }
  return result;
}

/// A causal multi-value register per entity. Concurrent deletes win over adds;
/// an explicit re-add after observing the deletion causally supersedes it.
/// Keep concurrent versions: discarding the apparent loser breaks associativity.
class SyncDocument {
  // v1 clients reject an unknown st| key, even for a tombstone. Keep this
  // optional preference outside their records map on the wire.
  static const creationFilterKey = 'st|shelfCreationFilter';

  SyncDocument({
    Map<String, int>? vector,
    Map<String, List<SyncVersion>>? records,
  }) : vector = vector ?? {},
       records = records ?? {};
  final Map<String, int> vector;
  final Map<String, List<SyncVersion>> records;

  Map<String, Map<String, dynamic>> get visible => {
    for (final e in records.entries) e.key: ?_selected(e.key, e.value),
  };

  // Only for checking projections written before read-time ordering. Never
  // use the legacy winner for a new edit or discard its concurrent siblings.
  Map<String, Map<String, dynamic>> get legacyWallProjection => {
    for (final e in records.entries)
      e.key: ?_selected(e.key, e.value, legacyWall: true),
  };

  static Map<String, dynamic>? _selected(
    String key,
    List<SyncVersion> versions, {
    bool legacyWall = false,
  }) {
    if (versions.any((v) => v.value == null)) return null;
    if (key.startsWith('s|book|') && versions.length > 1 && !legacyWall) {
      final (row, status) = _shelfWinners(versions);
      final result = {...row.value!}..remove('creationStatus');
      if (status.value!['creationStatus'] case final value?) {
        result['creationStatus'] = value;
      }
      return result;
    }
    int order(SyncVersion v) =>
        legacyWall ? v.wall : bookProgressTime(key, v.value) ?? v.wall;
    final sorted = [...versions]
      ..sort((a, b) {
        final time = order(a).compareTo(order(b));
        return time != 0 ? time : a.dot.compareTo(b.dot);
      });
    return sorted.isEmpty ? null : sorted.last.value;
  }

  // Resolve both fields from the complete causal frontier. An inherited
  // stamp already seen by another writer loses even with a skewed clock.
  static (SyncVersion, SyncVersion) _shelfWinners(List<SyncVersion> versions) {
    SyncVersion winner(
      List<SyncVersion> rows,
      _Stamp Function(SyncVersion) stamp,
    ) {
      final candidates = rows.where((v) {
        final origin = stamp(v);
        return !rows.any(
          (other) =>
              stamp(other) != origin &&
              (other.seen[origin.actor] ?? 0) >= origin.counter,
        );
      }).toList();
      if (candidates.isEmpty) candidates.addAll(rows);
      candidates.sort((a, b) {
        final x = stamp(a), y = stamp(b);
        final time = x.wall.compareTo(y.wall);
        if (time != 0) return time;
        final source = '${x.actor}:${x.counter}'.compareTo(
          '${y.actor}:${y.counter}',
        );
        if (source != 0) return source;
        final wall = a._stamp.wall.compareTo(b._stamp.wall);
        return wall != 0 ? wall : a.dot.compareTo(b.dot);
      });
      return candidates.last;
    }

    if (versions.length == 1) return (versions.single, versions.single);
    final row = winner(versions, (v) => v._editStamp);
    final sameBook = versions
        .where((v) => v.value!['addedAt'] == row.value!['addedAt'])
        .toList();
    final known = sameBook
        .where((v) => const {0, 1, 4}.contains(v.value!['creationStatus']))
        .toList();
    return (
      row,
      winner(known.isEmpty ? sameBook : known, (v) => v._statusStamp),
    );
  }

  void change(
    String key,
    Map<String, dynamic>? value, {
    required String actor,
    required int wall,
  }) {
    if (!syncActorPattern.hasMatch(actor)) throw ArgumentError('actor');
    if ((!vector.containsKey(actor) && vector.length >= 64) ||
        (vector[actor] ?? 0) >= 9007199254740991) {
      throw const FormatException('同步设备数量或版本超过限制');
    }
    // The document vector advances even for records hidden by sync scope.
    // Allocate counters globally, but only supersede versions of this key
    // that we actually saw, including their ancestors and concurrent siblings.
    final context = <String, int>{};
    void observe(String writer, int counter) {
      if (counter > (context[writer] ?? 0)) context[writer] = counter;
    }

    final next = (vector[actor] ?? 0) + 1;
    _Stamp? editStamp, statusStamp;
    final previous = records[key];
    if (previous != null) {
      for (final version in previous) {
        observe(version.actor, version.counter);
        version.seen.forEach(observe);
      }
    }
    if (key.startsWith('s|book|') &&
        value != null &&
        previous != null &&
        previous.isNotEmpty &&
        previous.every((v) => v.value != null)) {
      final (row, status) = _shelfWinners(previous);
      final before = row.value!;
      if (before['addedAt'] == value['addedAt']) {
        // A probe may refresh the cover and fill missing metadata together
        // with the status. Only explicit edits advance the user fields.
        final edited = value['editedFields'];
        if (before['pinnedAt'] == value['pinnedAt'] &&
            before['note'] == value['note'] &&
            syncJson(before['editedFields']) == syncJson(edited) &&
            (edited is! List ||
                edited.every(
                  (field) => syncJson(before[field]) == syncJson(value[field]),
                ))) {
          editStamp = row._editStamp;
        }
        if (status.value!['creationStatus'] == value['creationStatus']) {
          statusStamp = status._statusStamp;
        }
      }
    }
    // v1 readers only compare wall. A refresh must not outrank a manual
    // edit when a peer relays the row without the optional field stamps.
    final version =
        SyncVersion(actor, next, editStamp?.wall ?? wall, context, value)
          .._edit = editStamp
          .._status = statusStamp
          .._refreshWall = editStamp == null ? null : wall;
    records[key] = [version];
    vector[actor] = next;
  }

  // A v1 reader normalizes th|meta to a fixed set of fields. Put the hint
  // alongside the version so the old client's persisted value still validates.
  // Theme packages, in contrast, preserve extra fields within the package.
  static Map<String, dynamic> _encodeRecord(String key, SyncVersion version) {
    final raw = version.toJson();
    final value = version.value;
    if (key.startsWith('s|book|')) {
      if (version._refreshWall case final time?) raw['refreshWall'] = time;
      for (final entry in {
        'edit': version._edit,
        'status': version._status,
      }.entries) {
        if (entry.value case final stamp?) {
          raw[entry.key] = [stamp.actor, stamp.counter, stamp.wall];
        }
      }
    }
    if (key == 'th|meta' && ThemeBackup.isV2Style(value?['appThemeStyle'])) {
      raw['value'] = {...value!, 'appThemeStyle': 'classic'};
      raw['appThemeStyleV2'] = value['appThemeStyle'];
    } else if (key.startsWith('thp|') && value != null) {
      raw['value'] = ThemeBackup.packageForV1(value);
    }
    return raw;
  }

  static SyncVersion _decodeRecord(String key, Map<String, dynamic> raw) {
    final version = SyncVersion.fromJson(raw);
    final value = version.value;
    if (value != null) {
      if (key.startsWith('s|book|')) {
        _Stamp? stamp(Object? data) {
          if (data == null) return null;
          if (data case [String actor, int counter, int wall]
              when counter > 0 &&
                  counter <= (version.seen[actor] ?? 0) &&
                  wall >= 0 &&
                  wall <= 8640000000000000) {
            return (actor: actor, counter: counter, wall: wall);
          }
          throw const FormatException('书架字段版本无效');
        }

        version._edit = stamp(raw['edit']);
        version._status = stamp(raw['status']);
        final refresh = raw['refreshWall'];
        if (version._edit != null) {
          if (version._edit!.wall != version.wall ||
              refresh is! int ||
              refresh < 0 ||
              refresh > 8640000000000000) {
            throw const FormatException('书架刷新时间无效');
          }
          version._refreshWall = refresh;
        }
      }
      if (key == 'th|meta' &&
          value['appThemeStyle'] == 'classic' &&
          ThemeBackup.isV2Style(raw['appThemeStyleV2'])) {
        value['appThemeStyle'] = raw['appThemeStyleV2'];
      } else if (key.startsWith('thp|')) {
        ThemeBackup.restorePackageStyle(value);
      }
    }
    return version;
  }

  void merge(SyncDocument other) {
    final nextVector = Map<String, int>.from(vector);
    final nextRecords = Map<String, List<SyncVersion>>.from(records);
    for (final e in other.vector.entries) {
      if (e.value > (nextVector[e.key] ?? 0)) nextVector[e.key] = e.value;
    }
    if (nextVector.length > 64 ||
        {...records.keys, ...other.records.keys}.length > 150000) {
      throw const FormatException('同步设备或记录数量超过限制');
    }
    for (final e in other.records.entries) {
      final all = <String, SyncVersion>{};
      for (final v in [...?records[e.key], ...e.value]) {
        final prior = all[v.dot];
        if (prior != null && syncJson(prior.toJson()) != syncJson(v.toJson())) {
          // Old peers drop the optional hint when relaying a version. Only
          // coalesce if the entire v1 record (including clocks) is identical.
          if (e.key == 'th|meta') {
            final a = _encodeRecord(e.key, prior)..remove('appThemeStyleV2');
            final b = _encodeRecord(e.key, v)..remove('appThemeStyleV2');
            if (syncJson(a) == syncJson(b)) {
              all[v.dot] = ThemeBackup.isV2Style(prior.value?['appThemeStyle'])
                  ? prior
                  : v;
              continue;
            }
          }
          throw const FormatException('同一设备版本出现不同内容，请更换设备身份');
        }
        // Older peers relay the identical v1 row without field stamps.
        if (prior != null && e.key.startsWith('s|book|')) {
          if (prior._edit == v._edit &&
              prior._status == v._status &&
              prior._refreshWall == v._refreshWall) {
            continue;
          }
          if (v._edit == null && v._status == null) continue;
          if (prior._edit != null || prior._status != null) {
            throw const FormatException('同一设备版本出现不同书架字段版本');
          }
        }
        all[v.dot] = v;
      }
      final frontier =
          all.values
              .where(
                (v) => !all.values.any((candidate) => candidate.observes(v)),
              )
              .toList()
            ..sort((a, b) => a.dot.compareTo(b.dot));
      if (frontier.length > 64) {
        throw const FormatException('同步记录并发版本过多');
      }
      nextRecords[e.key] = frontier;
    }
    vector
      ..clear()
      ..addAll(nextVector);
    records
      ..clear()
      ..addAll(nextRecords);
  }

  Map<String, dynamic> toJson() => {
    'vector': vector,
    'records': {
      for (final e in records.entries)
        if (e.key != creationFilterKey)
          e.key: e.value.map((v) => _encodeRecord(e.key, v)).toList(),
    },
    if (records[creationFilterKey] case final versions?)
      'shelfCreationFilter': [for (final v in versions) v.toJson()],
  };
  SyncDocument copy() => SyncDocument.fromJson(toJson());
  factory SyncDocument.fromJson(Map<String, dynamic> raw) {
    final vector = _vector(raw['vector']);
    final rows = raw['records'];
    if (rows is! Map || rows.length > 150000) {
      throw const FormatException('同步记录数量无效');
    }
    final filter = raw['shelfCreationFilter'];
    if (filter != null &&
        (rows.containsKey(creationFilterKey) || rows.length == 150000)) {
      throw const FormatException('作品筛选同步记录无效');
    }
    final records = filter == null
        ? rows
        : {...rows, creationFilterKey: filter};
    final result = <String, List<SyncVersion>>{};
    for (final e in records.entries) {
      if (e.key is! String ||
          (e.key as String).length > 300 ||
          e.value is! List ||
          (e.value as List).isEmpty ||
          (e.value as List).length > 64) {
        throw const FormatException('同步记录格式无效');
      }
      final values = (e.value as List)
          .map(
            (v) => _decodeRecord(
              e.key as String,
              Map<String, dynamic>.from(v as Map),
            ),
          )
          .toList();
      for (final v in values) {
        if ((vector[v.actor] ?? 0) < v.counter ||
            v.seen.entries.any((e) => (vector[e.key] ?? 0) < e.value)) {
          throw const FormatException('同步记录缺少因果上下文');
        }
      }
      final dots = values.map((v) => v.dot).toSet();
      if (dots.length != values.length ||
          values.any((v) => values.any((candidate) => candidate.observes(v)))) {
        throw const FormatException('同步记录因果前沿无效');
      }
      result[e.key as String] = values;
    }
    return SyncDocument(vector: vector, records: result);
  }
}

class SyncSlot {
  SyncSlot(this.device, this.sequence, this.document);
  final String device;
  final int sequence;
  final SyncDocument document;
  String get filename => '$device.${sequence.isEven ? 'a' : 'b'}.json';
  Uint8List encode() {
    final body = {
      'format': 'fqapp.multi-device-sync',
      'version': 1,
      'device': device,
      'sequence': sequence,
      'document': document.toJson(),
    };
    final bytes = utf8.encode(
      syncJson({
        'body': body,
        'sha256': sha256.convert(utf8.encode(syncJson(body))).toString(),
      }),
    );
    if (bytes.length > syncMaxBytes) {
      throw const FormatException('同步快照超过32MB，已保留本地记录');
    }
    return Uint8List.fromList(bytes);
  }

  factory SyncSlot.decode(Uint8List bytes, String filename) {
    if (bytes.length > syncMaxBytes) throw const FormatException('同步文件过大');
    final outer = jsonDecode(utf8.decode(bytes)) as Map;
    final body = Map<String, dynamic>.from(outer['body'] as Map);
    if (sha256.convert(utf8.encode(syncJson(body))).toString() !=
        outer['sha256']) {
      throw const FormatException('同步文件校验失败，可能尚未写完');
    }
    final device = body['device'], sequence = body['sequence'];
    if (body['format'] != 'fqapp.multi-device-sync' ||
        body['version'] != 1 ||
        device is! String ||
        !syncActorPattern.hasMatch(device) ||
        sequence is! int ||
        sequence < 1 ||
        sequence > 9007199254740991) {
      throw const FormatException('同步文件格式不兼容');
    }
    final slot = SyncSlot(
      device,
      sequence,
      SyncDocument.fromJson(Map<String, dynamic>.from(body['document'] as Map)),
    );
    if (filename != slot.filename) throw const FormatException('同步文件身份不匹配');
    return slot;
  }
}
