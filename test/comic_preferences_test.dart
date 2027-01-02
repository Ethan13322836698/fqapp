import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/comic_preferences.dart';
import 'package:fqapp/widgets/comic/comic_trim.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'independent snapshots persist, restore global values and stay scoped',
    () async {
      SharedPreferences.setMockInitialValues({'q': 75, 'paper': 'light'});
      final store = await SharedPreferences.getInstance();
      ComicPreferences read() => ComicPreferences(store, 'one');
      final p = read();
      expect(p.enabled, false);
      await p.toggle(true, {'q': 75, 'paper': 'light'});
      await p.write('q', 50);
      final other = ComicPreferences(store, 'two');
      expect(other.get('q'), 75);
      await other.write('paper', 'dark');
      expect(read().get('paper'), 'light');
      expect(read().get('q'), 50);
      await p.toggle(false, {});
      expect(read().get('q'), 75);
      expect(read().get('paper'), 'dark');
      await p.toggle(true, {'q': 100});
      expect(read().get('q'), 50);
    },
  );
  test('malformed profiles fall back to shared preferences', () async {
    SharedPreferences.setMockInitialValues({
      'q': 75,
      'comic_reader_profile.v1.one': '{',
    });
    final p = ComicPreferences(await SharedPreferences.getInstance(), 'one');
    expect(p.enabled, false);
    expect(p.get('q'), 75);
  });
  test(
    'white margins preserve bleed, transparent, asymmetric and empty pages',
    () {
      const whole = Rect.fromLTWH(0, 0, 1, 1);
      final pixels = Uint8List(40000)..fillRange(0, 40000, 255);
      expect(comicTrimBounds(pixels, 100, 100), whole);
      for (int y = 10; y < 90; y++) {
        for (int x = 10; x < 90; x++) {
          pixels[4 * (y * 100 + x)] = 0;
        }
      }
      expect(
        comicTrimBounds(pixels, 100, 100),
        const Rect.fromLTRB(.08, .08, .92, .92),
      );
      pixels[4 * 5000] = 0;
      expect(
        comicTrimBounds(pixels, 100, 100),
        const Rect.fromLTRB(0, .08, 1, .92),
      );
      pixels[3] = 0;
      expect(comicTrimBounds(pixels, 100, 100), whole);
    },
  );
}
