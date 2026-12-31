package com.expresshub.app.auth

import kotlinx.serialization.Serializable
import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * This type is encoded only as part of the encrypted, per-account Session.
 * The request Cookie header does not carry domain, path, expiry or HttpOnly.
 * Use the browser-supplied Set-Cookie attributes when re-opening a WebView.
 * No host-only credential is widened to a parent domain.
 */
@Serializable
class WebCookie(
    val origin: String,
    val setting: String,
    val expiresAt: Long
) {
    fun valid(site: Site, now: Long = System.currentTimeMillis()): Cookie? {
        if (expiresAt <= now || !site.readable(origin) || site.origin(origin) != origin ||
            setting.length !in 3..16384 || '\n' in setting || '\r' in setting) return null
        val cookie = Cookie.parse(origin.toHttpUrlOrNull() ?: return null, setting) ?: return null
        if (!site.readable("https://" + cookie.domain) || !cookie.secure || cookie.expiresAt <= now) return null
        if (cookie.name.startsWith("__Host-") && (!cookie.hostOnly || cookie.path != "/")) return null
        return cookie
    }

    companion object {
        fun capture(site: Site, url: String, line: String): WebCookie? {
            if (!site.readable(url) || line.length !in 3..16384 || '\r' in line || '\n' in line) return null
            val source = url.toHttpUrlOrNull() ?: return null
            val parsed = Cookie.parse(source, line) ?: return null
            if (parsed.expiresAt <= System.currentTimeMillis() || !site.readable("https://" + parsed.domain) || !parsed.matches(source)) return null
            val attrs = line.split(';').drop(1).map { it.trim() }
            // Partition keys cannot be reconstructed from a Set-Cookie line.
            if (attrs.any { it.equals("Partitioned", true) }) return null
            val domain = attrs.firstOrNull { it.startsWith("Domain=",true) }?.substringAfter('=')?.trim()
            // Chromium describes host-only cookies with the exact host (no leading dot).
            // A sibling match is evidence of a domain cookie, never promote on a guess.
            val scope = domain != null && (domain.startsWith(".") || parsed.domain != source.host)
            val setting = buildString {
                append(parsed.name); append('='); append(parsed.value)
                if (scope) { append("; Domain=."); append(parsed.domain) }
                append("; Path="); append(parsed.path)
                append("; Secure")
                if (parsed.httpOnly) append("; HttpOnly")
                attrs.firstOrNull { it.matches(Regex("SameSite=(Strict|Lax|None)", RegexOption.IGNORE_CASE)) }
                    ?.let { append("; "); append(it) }
                // A refresh must never restart an existing cookie's Max-Age.
                if (parsed.persistent) {
                    val date = java.time.Instant.ofEpochMilli(parsed.expiresAt).atZone(java.time.ZoneOffset.UTC)
                    append("; Expires=")
                    append(java.time.format.DateTimeFormatter.RFC_1123_DATE_TIME.format(date))
                }
            }
            val value = WebCookie(site.origin(url),setting,parsed.expiresAt)
            return value.takeIf { it.valid(site) != null }
        }
    }
}
