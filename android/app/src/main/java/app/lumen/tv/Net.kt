package app.lumen.tv

import okhttp3.OkHttpClient
import java.net.URI
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/** One HTTP client for the whole app. */
object Http {
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .retryOnConnectionFailure(true)
        .build()
}

/**
 * IPTV panels often whitelist specific player apps and answer anything else with odd codes
 * (403, 458, 461…). Try the common ones in order and remember, per host, which one works.
 * Same list and order as server.js.
 */
object Ua {
    val all = listOf(
        "VLC/3.0.20 LibVLC/3.0.20",
        "IPTVSmartersPro",
        "okhttp/4.12.0",
        "TiviMate/4.7.0 (Linux; Android 12)",
        "Lavf/60.16.100",
        "Mozilla/5.0 (Linux; Android 11; AFTKA) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36",
    )
    private val known = ConcurrentHashMap<String, String>()
    fun host(url: String): String = try { URI(url).authority ?: "" } catch (_: Exception) { "" }
    fun order(host: String): List<String> = known[host]?.let { k -> listOf(k) + all.filter { it != k } } ?: all
    fun remember(host: String, ua: String) { known[host] = ua }
    fun rejected(code: Int) = code >= 400 && code != 401 && code != 404 && code != 416
}
