package com.fqapp.fqapp

internal object FanqieWebViewCompat {
    // fanqienovel.com/main/writer/login bundles ES2021 logical assignment
    // operators (??=, ||=), which fail with SyntaxError below Chrome 85.
    const val MIN_ES2021_SYNTAX_CHROMIUM = 85

    // Runtime APIs like Object.hasOwn (93), Array.at (92), structuredClone (98)
    // are polyfilled via the page's own CSP nonce below Chrome 98.
    const val MIN_MODERN_API_CHROMIUM = 98

    const val MAX_COOKIE_LENGTH = 12 * 1024

    private val SESSION_COOKIE_KEYS = setOf("sessionid", "sessionid_ss", "sid_tt")
    private val VERSION_MAJOR_REGEX = Regex("""^\s*(\d{1,4})(?:\.|\s|$)""")
    private val UA_CHROME_MAJOR_REGEX = Regex("""Chrome/(\d{1,4})(?:\.|\s|$)""")
    private val SCRIPT_NONCE_REGEX = Regex("""<script\b[^>]*\bnonce=["']([^"']+)["']""", RegexOption.IGNORE_CASE)
    private val HEAD_OPEN_REGEX = Regex("""<head\b[^>]*>""", RegexOption.IGNORE_CASE)

    private val STATIC_JS_HOSTS = listOf(
        "fanqienovel.com",
        "fanqieopen.com",
        "fqnovelstatic.com",
        "shortdramas.com",
        "byteimg.com",
        "bytescm.com",
        "bytetos.com",
        "bytedance.com",
        "bytegoofy.com",
        "byted-static.com",
        "pstatp.com",
        "zijieapi.com",
        "snssdk.com",
    )

    private val SKIP_JS_PATH_MARKERS = listOf(
        "secsdk",
        "sdk-glue",
        "captcha",
        "web-cmp",
        "polyfill",
    )

    fun parseChromiumMajor(versionName: String?, userAgent: String? = null): Int? {
        val fromPkg = versionName
            ?.let { VERSION_MAJOR_REGEX.find(it)?.groupValues?.getOrNull(1)?.toIntOrNull() }
            ?.takeIf { it in 1..9999 }
        if (fromPkg != null) return fromPkg
        return userAgent
            ?.let { UA_CHROME_MAJOR_REGEX.find(it)?.groupValues?.getOrNull(1)?.toIntOrNull() }
            ?.takeIf { it in 1..9999 }
    }

    fun needsSyntaxLowering(chromiumMajor: Int?): Boolean =
        chromiumMajor != null && chromiumMajor < MIN_ES2021_SYNTAX_CHROMIUM

    fun needsRuntimePolyfill(chromiumMajor: Int?): Boolean =
        chromiumMajor != null && chromiumMajor < MIN_MODERN_API_CHROMIUM

    fun shouldInterceptHtml(host: String?, path: String?, chromiumMajor: Int?): Boolean {
        if (!needsRuntimePolyfill(chromiumMajor)) return false
        val normalizedHost = host?.lowercase().orEmpty()
        if (normalizedHost != "fanqienovel.com" && !normalizedHost.endsWith(".fanqienovel.com")) return false
        val normalizedPath = path.orEmpty()
        return normalizedPath.startsWith("/main/writer") || normalizedPath == "/" || normalizedPath.isEmpty()
    }

    fun shouldInterceptScript(host: String?, path: String?, chromiumMajor: Int?): Boolean {
        if (!needsSyntaxLowering(chromiumMajor)) return false
        val normalizedHost = host?.lowercase().orEmpty()
        val hostAllowed = STATIC_JS_HOSTS.any { normalizedHost == it || normalizedHost.endsWith(".$it") }
        if (!hostAllowed) return false
        val normalizedPath = path?.lowercase().orEmpty()
        if (!normalizedPath.endsWith(".js") && !normalizedPath.endsWith(".mjs")) return false
        return SKIP_JS_PATH_MARKERS.none { normalizedPath.contains(it) }
    }

    fun isLikelySyntaxOrCompatError(message: String?): Boolean {
        val text = message?.lowercase() ?: return false
        return text.contains("syntaxerror") ||
            text.contains("unexpected token") ||
            text.contains("is not a function") ||
            text.contains("object.hasown") ||
            text.contains("replaceall") ||
            text.contains("globalthis")
    }

    fun normalizeSessionCookie(raw: String?): String? {
        if (raw == null) return null
        var value = raw.trim()
        if (value.startsWith("cookie:", ignoreCase = true)) {
            value = value.substring(7).trim()
        }
        if (value.isEmpty() || value.length > MAX_COOKIE_LENGTH) return null
        if (value.any { it < ' ' || it == '\u007F' }) return null
        val hasSession = value.split(';').any { part ->
            val pair = part.trim().split('=', limit = 2)
            pair.size == 2 && pair[0].trim() in SESSION_COOKIE_KEYS && pair[1].trim().isNotEmpty()
        }
        return value.takeIf { hasSession }
    }

    /**
     * Injects ES5 runtime polyfills into the login HTML <head>, reusing the
     * document's existing CSP script nonce when present.
     */
    fun injectCompatPolyfill(html: String): String {
        if (html.contains("__fqCompatPolyfilled")) return html
        val nonce = SCRIPT_NONCE_REGEX.find(html)?.groupValues?.getOrNull(1)
        val nonceAttr = if (nonce != null) " nonce=\"$nonce\"" else ""
        val tag = "<script$nonceAttr>$RUNTIME_POLYFILL_JS</script>"
        val headMatch = HEAD_OPEN_REGEX.find(html)
        return if (headMatch != null) {
            val insertAt = headMatch.range.last + 1
            html.substring(0, insertAt) + tag + html.substring(insertAt)
        } else {
            tag + html
        }
    }

    /**
     * Lexer-aware lowering of ES2021 logical assignment operators
     * (`??=`, `||=`, `&&=`) into ES2020 equivalents supported by Chromium 80+:
     *   `lhs ??= rhs` -> `(lhs ?? (lhs = (rhs)))`
     *   `lhs ||= rhs` -> `(lhs || (lhs = (rhs)))`
     *   `lhs &&= rhs` -> `(lhs && (lhs = (rhs)))`
     *
     * Strings, template literals, comments, and regex literals are preserved verbatim.
     */
    fun lowerLogicalAssignments(source: String): String {
        if (!source.contains("??=") && !source.contains("||=") && !source.contains("&&=")) {
            return source
        }
        var current = source
        repeat(8) {
            val next = lowerLogicalAssignmentsPass(current)
            if (next == current) return current
            current = next
            if (!current.contains("??=") && !current.contains("||=") && !current.contains("&&=")) {
                return current
            }
        }
        return current
    }

    private enum class TokType { IDENT, NUMBER, STRING, REGEX, OP, PUNCT }

    private data class Tok(
        val type: TokType,
        val start: Int,
        val end: Int,
        val text: String,
        val hadNewlineBefore: Boolean,
    )

    private val REGEX_PRECEDING_KEYWORDS = setOf(
        "return", "case", "throw", "in", "of", "typeof", "void", "delete",
        "new", "yield", "await", "else", "do",
    )

    private val REGEX_PRECEDING_PUNCT = setOf("(", "[", "{", ",", ";", ":", "?", "=>")

    private val CONTINUATION_PREV_OPS = setOf(
        "+", "-", "*", "/", "%", "**", "?", ":", "&&", "||", "??",
        "=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>=", ">>>=", "**=",
        "==", "!=", "===", "!==", "<", ">", "<=", ">=", "&", "|", "^", "<<", ">>", ">>>",
        "=>", ".", "?.", "(", "[", "{", ",",
    )

    private val CONTINUATION_PREV_KEYWORDS = setOf(
        "new", "typeof", "void", "delete", "await", "in", "of", "instanceof",
    )

    private val CONTINUATION_NEXT_OPS = setOf(
        ".", "?.", "?", ":", "&&", "||", "??", "+", "-", "*", "/", "%",
        "===", "!==", "==", "!=", "<", ">", "<=", ">=", "(", "[",
    )

    private fun tokenize(src: String): List<Tok> {
        val tokens = ArrayList<Tok>(src.length / 4 + 16)
        val n = src.length
        var i = 0
        var newlinePending = false
        var braceDepth = 0
        val templateBraceStack = ArrayDeque<Int>()

        fun isIdentStart(c: Char): Boolean =
            c == '_' || c == '$' || c == '#' || c.isLetter()

        fun isIdentPart(c: Char): Boolean =
            c == '_' || c == '$' || c.isLetterOrDigit()

        fun scanTemplate(startIdx: Int, fromOpenTick: Boolean) {
            var k = startIdx
            while (k < n) {
                val c = src[k]
                if (c == '\\') {
                    k += 2
                    continue
                }
                if (c == '`') {
                    k++
                    tokens.add(Tok(TokType.STRING, if (fromOpenTick) startIdx - 1 else startIdx, k, "`...`", newlinePending))
                    newlinePending = false
                    i = k
                    return
                }
                if (c == '$' && k + 1 < n && src[k + 1] == '{') {
                    tokens.add(Tok(TokType.PUNCT, k, k + 2, "\${", newlinePending))
                    newlinePending = false
                    braceDepth++
                    templateBraceStack.addLast(braceDepth)
                    i = k + 2
                    return
                }
                k++
            }
            i = n
        }

        while (i < n) {
            val c = src[i]
            // Whitespace
            if (c == ' ' || c == '\t' || c == '\u000C' || c == '\u00A0' || c == '\uFEFF') {
                i++
                continue
            }
            if (c == '\n' || c == '\r') {
                newlinePending = true
                i++
                continue
            }
            // Comments
            if (c == '/' && i + 1 < n && src[i + 1] == '/') {
                i += 2
                while (i < n && src[i] != '\n' && src[i] != '\r') i++
                continue
            }
            if (c == '/' && i + 1 < n && src[i + 1] == '*') {
                i += 2
                while (i + 1 < n && !(src[i] == '*' && src[i + 1] == '/')) {
                    if (src[i] == '\n' || src[i] == '\r') newlinePending = true
                    i++
                }
                i = (i + 2).coerceAtMost(n)
                continue
            }
            // String literals
            if (c == '\'' || c == '"') {
                val start = i
                val quote = c
                i++
                while (i < n) {
                    val ch = src[i]
                    if (ch == '\\') {
                        i += 2
                    } else if (ch == quote) {
                        i++
                        break
                    } else {
                        i++
                    }
                }
                tokens.add(Tok(TokType.STRING, start, i, src.substring(start, i), newlinePending))
                newlinePending = false
                continue
            }
            // Template literal start
            if (c == '`') {
                i++
                scanTemplate(i, fromOpenTick = true)
                continue
            }
            // Closing brace that may resume a template literal
            if (c == '}') {
                if (templateBraceStack.isNotEmpty() && templateBraceStack.last() == braceDepth) {
                    templateBraceStack.removeLast()
                    braceDepth--
                    tokens.add(Tok(TokType.PUNCT, i, i + 1, "}", newlinePending))
                    newlinePending = false
                    i++
                    scanTemplate(i, fromOpenTick = false)
                    continue
                }
                braceDepth = (braceDepth - 1).coerceAtLeast(0)
                tokens.add(Tok(TokType.PUNCT, i, i + 1, "}", newlinePending))
                newlinePending = false
                i++
                continue
            }
            if (c == '{') {
                braceDepth++
                tokens.add(Tok(TokType.PUNCT, i, i + 1, "{", newlinePending))
                newlinePending = false
                i++
                continue
            }
            // Regex literal vs division
            if (c == '/' && !(i + 1 < n && src[i + 1] == '=')) {
                val prev = tokens.lastOrNull()
                val isRegex = prev == null ||
                    prev.type == TokType.OP ||
                    prev.text in REGEX_PRECEDING_PUNCT ||
                    (prev.type == TokType.IDENT && prev.text in REGEX_PRECEDING_KEYWORDS)
                if (isRegex) {
                    val start = i
                    i++
                    var inClass = false
                    while (i < n) {
                        val ch = src[i]
                        if (ch == '\\') {
                            i += 2
                        } else if (ch == '[') {
                            inClass = true
                            i++
                        } else if (ch == ']') {
                            inClass = false
                            i++
                        } else if (ch == '/' && !inClass) {
                            i++
                            while (i < n && src[i].isLetter()) i++
                            break
                        } else if (ch == '\n' || ch == '\r') {
                            break
                        } else {
                            i++
                        }
                    }
                    tokens.add(Tok(TokType.REGEX, start, i, src.substring(start, i), newlinePending))
                    newlinePending = false
                    continue
                }
            }
            // Numbers
            if (c.isDigit() || (c == '.' && i + 1 < n && src[i + 1].isDigit())) {
                val start = i
                i++
                while (i < n && (src[i].isLetterOrDigit() || src[i] == '_' || src[i] == '.')) {
                    if ((src[i] == 'e' || src[i] == 'E') && i + 1 < n && (src[i + 1] == '+' || src[i + 1] == '-')) {
                        i += 2
                    } else {
                        i++
                    }
                }
                tokens.add(Tok(TokType.NUMBER, start, i, src.substring(start, i), newlinePending))
                newlinePending = false
                continue
            }
            // Identifiers / keywords
            if (isIdentStart(c)) {
                val start = i
                i++
                while (i < n && isIdentPart(src[i])) i++
                tokens.add(Tok(TokType.IDENT, start, i, src.substring(start, i), newlinePending))
                newlinePending = false
                continue
            }
            // Multi-char operators
            val four = if (i + 4 <= n) src.substring(i, i + 4) else ""
            if (four == ">>>=") {
                tokens.add(Tok(TokType.OP, i, i + 4, four, newlinePending))
                newlinePending = false
                i += 4
                continue
            }
            val three = if (i + 3 <= n) src.substring(i, i + 3) else ""
            if (three in setOf("??=", "||=", "&&=", "===", "!==", ">>>", "**=", "<<=", ">>=", "...")) {
                tokens.add(Tok(TokType.OP, i, i + 3, three, newlinePending))
                newlinePending = false
                i += 3
                continue
            }
            val two = if (i + 2 <= n) src.substring(i, i + 2) else ""
            if (two in setOf(
                    "=>", "?.", "??", "||", "&&", "++", "--", "==", "!=", "<=", ">=",
                    "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<", ">>", "**",
                )
            ) {
                val type = if (two == "=>") TokType.PUNCT else TokType.OP
                tokens.add(Tok(type, i, i + 2, two, newlinePending))
                newlinePending = false
                i += 2
                continue
            }
            // Single-char punctuator or operator
            val single = c.toString()
            val type = if (c in "()[],;:?") TokType.PUNCT else TokType.OP
            tokens.add(Tok(type, i, i + 1, single, newlinePending))
            newlinePending = false
            i++
        }
        return tokens
    }

    private fun lowerLogicalAssignmentsPass(source: String): String {
        val tokens = tokenize(source)
        val opIndices = tokens.indices.filter {
            tokens[it].type == TokType.OP && tokens[it].text in setOf("??=", "||=", "&&=")
        }
        if (opIndices.isEmpty()) return source

        data class Replacement(val start: Int, val end: Int, val text: String)
        val replacements = ArrayList<Replacement>()
        var lastEnd = -1

        for (opIdx in opIndices) {
            val lhsStartIdx = findLhsStart(tokens, opIdx - 1) ?: continue
            val rhsEndIdx = findRhsEnd(tokens, opIdx + 1) ?: continue
            // If RHS itself contains another logical assignment, defer this outer
            // one to the next pass so inner expressions are lowered first.
            val hasNestedOp = (opIdx + 1..rhsEndIdx).any {
                tokens[it].type == TokType.OP && tokens[it].text in setOf("??=", "||=", "&&=")
            }
            if (hasNestedOp) continue

            val spanStart = tokens[lhsStartIdx].start
            val spanEnd = tokens[rhsEndIdx].end
            if (spanStart < lastEnd) continue

            val lhs = source.substring(spanStart, tokens[opIdx - 1].end)
            val rhs = source.substring(tokens[opIdx + 1].start, spanEnd)
            val baseOp = when (tokens[opIdx].text) {
                "??=" -> "??"
                "||=" -> "||"
                "&&=" -> "&&"
                else -> continue
            }
            replacements.add(Replacement(spanStart, spanEnd, "($lhs $baseOp ($lhs = ($rhs)))"))
            lastEnd = spanEnd
        }

        if (replacements.isEmpty()) return source
        val out = StringBuilder(source.length + replacements.size * 32)
        var cursor = 0
        for (rep in replacements) {
            out.append(source, cursor, rep.start)
            out.append(rep.text)
            cursor = rep.end
        }
        out.append(source, cursor, source.length)
        return out.toString()
    }

    private fun findLhsStart(tokens: List<Tok>, endIdx: Int): Int? {
        if (endIdx < 0) return null
        var i = endIdx
        while (i >= 0) {
            val tok = tokens[i]
            when {
                tok.text == "]" -> {
                    i = matchBackward(tokens, i, "[", "]") ?: return null
                    i--
                }
                tok.text == ")" -> {
                    i = matchBackward(tokens, i, "(", ")") ?: return null
                    // Parenthesized expression is the base of the LHS chain.
                    return i
                }
                tok.type == TokType.IDENT -> {
                    if (i > 0 && (tokens[i - 1].text == "." || tokens[i - 1].text == "?.")) {
                        i -= 2
                    } else {
                        return i
                    }
                }
                else -> return null
            }
        }
        return null
    }

    private fun matchBackward(tokens: List<Tok>, closeIdx: Int, open: String, close: String): Int? {
        var depth = 0
        for (i in closeIdx downTo 0) {
            val text = tokens[i].text
            if (text == close) depth++
            else if (text == open) {
                depth--
                if (depth == 0) return i
            }
        }
        return null
    }

    private fun findRhsEnd(tokens: List<Tok>, startIdx: Int): Int? {
        if (startIdx >= tokens.size) return null
        var paren = 0
        var bracket = 0
        var brace = 0
        var ternary = 0
        var i = startIdx
        while (i < tokens.size) {
            val tok = tokens[i]
            if (paren == 0 && bracket == 0 && brace == 0) {
                if (tok.text == "?") {
                    ternary++
                } else if (tok.text == ":") {
                    if (ternary > 0) ternary-- else break
                } else if (tok.text in setOf(",", ";", ")", "]", "}")) {
                    break
                } else if (i > startIdx && tok.hadNewlineBefore) {
                    val prev = tokens[i - 1]
                    val continues = prev.text in CONTINUATION_PREV_OPS ||
                        (prev.type == TokType.IDENT && prev.text in CONTINUATION_PREV_KEYWORDS) ||
                        tok.text in CONTINUATION_NEXT_OPS
                    if (!continues) break
                }
            }
            when (tok.text) {
                "(" -> paren++
                ")" -> paren--
                "[" -> bracket++
                "]" -> bracket--
                "{", "\${" -> brace++
                "}" -> brace--
            }
            i++
        }
        return if (i > startIdx) i - 1 else null
    }

    private val RUNTIME_POLYFILL_JS = """
        (function(){
          if(window.__fqCompatPolyfilled)return;
          window.__fqCompatPolyfilled=1;
          if(typeof Object.hasOwn!=='function'){
            Object.hasOwn=function(o,p){return Object.prototype.hasOwnProperty.call(Object(o),p);};
          }
          if(typeof String.prototype.replaceAll!=='function'){
            String.prototype.replaceAll=function(s,r){
              if(s instanceof RegExp){
                if(!s.global)throw new TypeError('replaceAll requires global RegExp');
                return this.replace(s,r);
              }
              return this.split(String(s)).join(typeof r==='function'?r():String(r));
            };
          }
          function atPolyfill(n){
            n=Math.trunc(n)||0;
            if(n<0)n+=this.length;
            if(n<0||n>=this.length)return undefined;
            return this[n];
          }
          if(typeof Array.prototype.at!=='function')Array.prototype.at=atPolyfill;
          if(typeof String.prototype.at!=='function')String.prototype.at=atPolyfill;
          if(typeof Array.prototype.findLast!=='function'){
            Array.prototype.findLast=function(fn,thisArg){
              for(var i=this.length-1;i>=0;i--){if(fn.call(thisArg,this[i],i,this))return this[i];}
              return undefined;
            };
          }
          if(typeof Array.prototype.findLastIndex!=='function'){
            Array.prototype.findLastIndex=function(fn,thisArg){
              for(var i=this.length-1;i>=0;i--){if(fn.call(thisArg,this[i],i,this))return i;}
              return -1;
            };
          }
          if(typeof Promise.any!=='function'){
            Promise.any=function(iterable){
              var items=Array.from(iterable||[]);
              return new Promise(function(resolve,reject){
                if(!items.length){reject(new Error('All promises were rejected'));return;}
                var errors=new Array(items.length),rejected=0;
                items.forEach(function(item,idx){
                  Promise.resolve(item).then(resolve,function(err){
                    errors[idx]=err;
                    if(++rejected===items.length)reject(new Error('All promises were rejected'));
                  });
                });
              });
            };
          }
          if(typeof window.structuredClone!=='function'){
            window.structuredClone=function(v){
              if(v===null||typeof v!=='object')return v;
              if(v instanceof Date)return new Date(v.getTime());
              if(v instanceof RegExp)return new RegExp(v.source,v.flags);
              if(Array.isArray(v))return v.map(window.structuredClone);
              var out={};
              for(var k in v){if(Object.prototype.hasOwnProperty.call(v,k))out[k]=window.structuredClone(v[k]);}
              return out;
            };
          }
          if(window.crypto&&typeof window.crypto.randomUUID!=='function'&&typeof window.crypto.getRandomValues==='function'){
            window.crypto.randomUUID=function(){
              var b=new Uint8Array(16);window.crypto.getRandomValues(b);
              b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
              var h=[];for(var i=0;i<16;i++)h.push((b[i]+256).toString(16).slice(1));
              return h.slice(0,4).join('')+'-'+h.slice(4,6).join('')+'-'+h.slice(6,8).join('')+'-'+h.slice(8,10).join('')+'-'+h.slice(10,16).join('');
            };
          }
        })();
    """.trimIndent()
}
