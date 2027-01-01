package com.fqapp.fqapp

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class FanqieWebViewCompatTest {
    @Test
    fun parsesChromiumMajorFromPackageVersionOrUserAgent() {
        assertEquals(83, FanqieWebViewCompat.parseChromiumMajor("83.0.4103.106"))
        assertEquals(126, FanqieWebViewCompat.parseChromiumMajor(" 126.0.6478.122 "))
        assertEquals(
            83,
            FanqieWebViewCompat.parseChromiumMajor(
                null,
                "Mozilla/5.0 (Linux; Android 11; MIX7) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/83.0.4103.106 Mobile Safari/537.36",
            ),
        )
        assertEquals(
            91,
            FanqieWebViewCompat.parseChromiumMajor(
                "custom-vendor-build",
                "Mozilla/5.0 Chrome/91.0.4472.114 Mobile Safari/537.36",
            ),
        )
        assertNull(FanqieWebViewCompat.parseChromiumMajor(null, null))
        assertNull(FanqieWebViewCompat.parseChromiumMajor("0.0.0", "Mozilla/5.0"))
    }

    @Test
    fun selectsInterceptionOnlyForLegacyWebViewsAndNonSecurityScripts() {
        assertTrue(FanqieWebViewCompat.needsSyntaxLowering(83))
        assertTrue(FanqieWebViewCompat.needsSyntaxLowering(84))
        assertFalse(FanqieWebViewCompat.needsSyntaxLowering(85))
        assertFalse(FanqieWebViewCompat.needsSyntaxLowering(null))

        assertTrue(FanqieWebViewCompat.needsRuntimePolyfill(83))
        assertTrue(FanqieWebViewCompat.needsRuntimePolyfill(97))
        assertFalse(FanqieWebViewCompat.needsRuntimePolyfill(98))
        assertFalse(FanqieWebViewCompat.needsRuntimePolyfill(null))

        assertTrue(FanqieWebViewCompat.shouldInterceptHtml("fanqienovel.com", "/main/writer/login", 83))
        assertFalse(FanqieWebViewCompat.shouldInterceptHtml("fanqienovel.com", "/main/writer/login", 126))
        assertFalse(FanqieWebViewCompat.shouldInterceptHtml("example.com", "/main/writer/login", 83))

        assertTrue(
            FanqieWebViewCompat.shouldInterceptScript(
                "lf-serial-static.fanqienovel.com",
                "/obj/novel-serial-cdn/toutiao/muye/main/static/js/main.1733007c.js",
                83,
            ),
        )
        assertTrue(
            FanqieWebViewCompat.shouldInterceptScript(
                "lf-fe-novel-admin.fanqieopen.com",
                "/obj/bucket-novel-admin/novel/fe/playlet_copyright_vmok/vmok-remote-entry.02df05cf.js",
                83,
            ),
        )
        // Security / captcha / polyfill scripts are never rewritten.
        assertFalse(
            FanqieWebViewCompat.shouldInterceptScript(
                "lf1-cdn-tos.bytegoofy.com",
                "/obj/goofy/secsdk/secsdk-lastest.umd.js",
                83,
            ),
        )
        assertFalse(
            FanqieWebViewCompat.shouldInterceptScript(
                "lf-c-flwb.bytetos.com",
                "/obj/rc-client-security/web/glue/1.0.0.65/sdk-glue.js",
                83,
            ),
        )
        assertFalse(
            FanqieWebViewCompat.shouldInterceptScript(
                "lf-serial-static.fanqienovel.com",
                "/obj/novel-serial-cdn/toutiao/muye/main/static/js/main.1733007c.js",
                85,
            ),
        )
    }

    @Test
    fun injectsCompatPolyfillWithPageNonceInsideHead() {
        val html = """<!DOCTYPE html><html><head><script nonce="abc-123-argus">window.x=1</script></head><body></body></html>"""
        val patched = FanqieWebViewCompat.injectCompatPolyfill(html)
        assertTrue(patched.startsWith("""<!DOCTYPE html><html><head><script nonce="abc-123-argus">"""))
        assertTrue(patched.contains("Object.hasOwn"))
        assertTrue(patched.contains("String.prototype.replaceAll"))
        assertTrue(patched.contains("Promise.any"))
        assertTrue(patched.contains("__fqCompatPolyfilled"))
        // Idempotent
        assertEquals(patched, FanqieWebViewCompat.injectCompatPolyfill(patched))
    }

    @Test
    fun lowersModuleFederationLogicalAssignmentsToEs2020() {
        val snippet =
            """function init(e,t,r,o){e.__FEDERATION__.__GLOBAL_PLUGIN__??=[],e.__FEDERATION__.__PRELOADED_MAP__??=new Map}""" +
                """function p(t,r,o,e){return t.plugins||=[],r.treeShaking||={},o[e]||=[],o[e]&&=o[e].slice(0)}"""
        val lowered = FanqieWebViewCompat.lowerLogicalAssignments(snippet)
        assertFalse("remaining ??= in: $lowered", lowered.contains("??="))
        assertFalse("remaining ||= in: $lowered", lowered.contains("||="))
        assertFalse("remaining &&= in: $lowered", lowered.contains("&&="))
        assertTrue(lowered.contains("(e.__FEDERATION__.__GLOBAL_PLUGIN__ ?? (e.__FEDERATION__.__GLOBAL_PLUGIN__ = ([])))"))
        assertTrue(lowered.contains("(e.__FEDERATION__.__PRELOADED_MAP__ ?? (e.__FEDERATION__.__PRELOADED_MAP__ = (new Map)))"))
        assertTrue(lowered.contains("(t.plugins || (t.plugins = ([])))"))
        assertTrue(lowered.contains("(r.treeShaking || (r.treeShaking = ({})))"))
        assertTrue(lowered.contains("(o[e] || (o[e] = ([])))"))
        assertTrue(lowered.contains("(o[e] && (o[e] = (o[e].slice(0))))"))
    }

    @Test
    fun preservesStringsCommentsRegexesAndHandlesNestedAndTemplateExpressions() {
        val clean = "var a = 1 + 2;"
        assertSame(clean, FanqieWebViewCompat.lowerLogicalAssignments(clean))

        val tricky = """
            var s1 = "a ??= 1";
            var s2 = 'b ||= 2';
            var s3 = `c &&= 3 ${'$'}{x ??= 4}`;
            var r = /a\?\?=b/g;
            // comment d ??= 5
            /* block e ||= 6 */
            var f = g ??= h ||= cond ? 1 : 2;
        """.trimIndent()
        val lowered = FanqieWebViewCompat.lowerLogicalAssignments(tricky)
        assertTrue(lowered.contains("""var s1 = "a ??= 1";"""))
        assertTrue(lowered.contains("""var s2 = 'b ||= 2';"""))
        assertTrue(lowered.contains("c &&= 3"))
        assertTrue(lowered.contains("(x ?? (x = (4)))"))
        assertTrue(lowered.contains("var r = /a\\?\\?=b/g;"))
        assertTrue(lowered.contains("// comment d ??= 5"))
        assertTrue(lowered.contains("/* block e ||= 6 */"))
        assertTrue(lowered.contains("(g ?? (g = ((h || (h = (cond ? 1 : 2))))))"))
    }

    @Test
    fun detectsSyntaxAndCompatibilityConsoleErrors() {
        assertTrue(FanqieWebViewCompat.isLikelySyntaxOrCompatError("Uncaught SyntaxError: Unexpected token '='"))
        assertTrue(FanqieWebViewCompat.isLikelySyntaxOrCompatError("TypeError: Object.hasOwn is not a function"))
        assertTrue(FanqieWebViewCompat.isLikelySyntaxOrCompatError("ReferenceError: globalThis is not defined"))
        assertFalse(FanqieWebViewCompat.isLikelySyntaxOrCompatError("Failed to load resource: net::ERR_BLOCKED_BY_CLIENT"))
        assertFalse(FanqieWebViewCompat.isLikelySyntaxOrCompatError(null))
    }

    @Test
    fun normalizesAndValidatesSessionCookies() {
        assertEquals(
            "sessionid=abc123; foo=bar",
            FanqieWebViewCompat.normalizeSessionCookie("  Cookie: sessionid=abc123; foo=bar  "),
        )
        assertEquals(
            "sid_tt=xyz",
            FanqieWebViewCompat.normalizeSessionCookie("sid_tt=xyz"),
        )
        assertEquals(
            "a=1; sessionid_ss=token99",
            FanqieWebViewCompat.normalizeSessionCookie("a=1; sessionid_ss=token99"),
        )
        assertNull(FanqieWebViewCompat.normalizeSessionCookie(null))
        assertNull(FanqieWebViewCompat.normalizeSessionCookie(""))
        assertNull(FanqieWebViewCompat.normalizeSessionCookie("foo=bar; baz=qux"))
        assertNull(FanqieWebViewCompat.normalizeSessionCookie("sessionid="))
        assertNull(FanqieWebViewCompat.normalizeSessionCookie("sessionid=abc\r\nX-Injected: 1"))
        assertNull(
            FanqieWebViewCompat.normalizeSessionCookie(
                "sessionid=" + "a".repeat(FanqieWebViewCompat.MAX_COOKIE_LENGTH),
            ),
        )
    }

    @Test
    fun selectsBestSideloadedWebViewCandidateWhenSystemWebViewIsOutdated() {
        assertEquals(83, FanqieWebViewCompat.parseChromiumMajor("83"))

        // Modern system WebView needs no swap.
        assertNull(
            WebViewUpgradePolicy.selectCandidate(
                systemPackage = "com.google.android.webview",
                systemMajor = 126,
                installedCandidates = listOf(
                    WebViewCandidate("com.android.chrome", "130.0.0.0", 130),
                ),
            ),
        )

        // System WebView 83 with sideloaded Google WebView + Chrome prefers channel priority >= 100.
        val chosen = WebViewUpgradePolicy.selectCandidate(
            systemPackage = "com.android.webview",
            systemMajor = 83,
            installedCandidates = listOf(
                WebViewCandidate("com.google.android.webview", "131.0.6778.135", 131),
                WebViewCandidate("com.android.chrome", "132.0.0.0", 132),
            ),
        )
        assertEquals("com.google.android.webview", chosen?.packageName)

        // Falls back to beta/dev/chrome when stable com.google.android.webview is also old.
        val fallback = WebViewUpgradePolicy.selectCandidate(
            systemPackage = "com.android.webview",
            systemMajor = 83,
            installedCandidates = listOf(
                WebViewCandidate("com.google.android.webview", "83.0.4103.106", 83),
                WebViewCandidate("com.google.android.webview.beta", "128.0.0.0", 128),
            ),
        )
        assertEquals("com.google.android.webview.beta", fallback?.packageName)

        // Falls back to any strictly newer >= 85 candidate if none reaches 100.
        val intermediate = WebViewUpgradePolicy.selectCandidate(
            systemPackage = "com.android.webview",
            systemMajor = 83,
            installedCandidates = listOf(
                WebViewCandidate("com.android.chrome", "92.0.4515.131", 92),
            ),
        )
        assertEquals("com.android.chrome", intermediate?.packageName)

        // Never swaps to same package or an older/too-old package.
        assertNull(
            WebViewUpgradePolicy.selectCandidate(
                systemPackage = "com.android.webview",
                systemMajor = 83,
                installedCandidates = listOf(
                    WebViewCandidate("com.android.webview", "83.0.4103.106", 83),
                    WebViewCandidate("com.google.android.webview", "81.0.4044.138", 81),
                ),
            ),
        )
    }
}
