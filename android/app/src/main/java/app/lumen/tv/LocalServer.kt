package app.lumen.tv

import android.content.Context
import android.util.JsonReader
import android.util.Log
import android.util.Xml
import fi.iki.elonen.NanoHTTPD
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response as OkResponse
import org.json.JSONArray
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.BufferedInputStream
import java.io.File
import java.io.FilterInputStream
import java.io.InputStream
import java.io.InputStreamReader
import java.net.URI
import java.net.URLEncoder
import java.security.MessageDigest
import java.text.Normalizer
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import java.util.zip.GZIPInputStream

/**
 * The Android twin of server.js: serves the UI from the APK and offers the same endpoints
 * (/proxy, /img, /api/state, /api/config, /api/logos, /api/epg, /api/badges, /api/tmdb, /api/subs/…).
 * Listens on 127.0.0.1 only.
 */
class LocalServer(private val ctx: Context, port: Int) : NanoHTTPD("127.0.0.1", port) {
    private val stateFile = File(ctx.filesDir, "lumen.json")
    private val cache = ctx.cacheDir
    private val baked: JSONObject = try { JSONObject(BuildConfig.BAKED_CONFIG) } catch (_: Exception) { JSONObject() }

    private class Code(private val code: Int) : Response.IStatus {
        override fun getRequestStatus() = code
        override fun getDescription() = "$code"
    }
    private fun status(code: Int): Response.IStatus = Response.Status.lookup(code) ?: Code(code)
    private fun text(code: Int, body: String, type: String = "text/plain") = newFixedLengthResponse(status(code), type, body)
    private fun json(code: Int, body: Any) = text(code, body.toString(), "application/json")

    override fun serve(s: IHTTPSession): Response = try {
        val host = s.headers["host"] ?: ""
        if (!Regex("^(localhost|127\\.0\\.0\\.1)(:\\d+)?$").matches(host) || s.headers["sec-fetch-site"] == "cross-site") text(403, "forbidden")
        else when (s.uri) {
            "/proxy" -> proxy(s)
            "/img" -> img(s)
            "/api/state" -> state(s)
            "/api/config" -> json(200, baked)
            "/api/logos" -> logos(s)
            "/api/epg" -> epg(s)
            "/api/badges" -> badgesApi(s)
            "/api/tmdb" -> tmdb(s)
            "/api/subs/status" -> json(200, JSONObject().put("search", baked.optString("openSubtitlesKey").isNotBlank()))
            "/api/subs/search" -> subsSearch(s)
            "/api/subs/file" -> subsFile(s)
            else -> static(s.uri)
        }
    } catch (e: Exception) {
        Log.w("Lumen", "serve ${s.uri}", e)
        text(502, "Error: ${e.message}")
    }

    private fun param(s: IHTTPSession, k: String): String? = s.parameters[k]?.firstOrNull()
    private fun body(s: IHTTPSession, max: Int): String {
        val len = (s.headers["content-length"] ?: "0").toIntOrNull() ?: 0
        if (len > max) throw IllegalStateException("too large")
        val buf = ByteArray(len)
        var off = 0
        while (off < len) { val n = s.inputStream.read(buf, off, len - off); if (n < 0) break; off += n }
        return String(buf, 0, off, Charsets.UTF_8)
    }
    private fun sha1(v: String) = MessageDigest.getInstance("SHA-1").digest(v.toByteArray()).joinToString("") { "%02x".format(it) }

    /* ---------- the UI ---------- */
    private val mime = mapOf("html" to "text/html; charset=utf-8", "js" to "text/javascript; charset=utf-8", "css" to "text/css; charset=utf-8",
        "svg" to "image/svg+xml", "png" to "image/png", "json" to "application/json", "m3u" to "audio/x-mpegurl")
    private fun static(uri: String): Response {
        var p = if (uri == "/" || uri.isEmpty()) "/index.html" else uri
        if (p.contains("..")) return text(403, "")
        p = "web$p"
        return try {
            val r = newChunkedResponse(Response.Status.OK, mime[p.substringAfterLast('.')] ?: "application/octet-stream", ctx.assets.open(p))
            r.addHeader("cache-control", "no-cache"); r
        } catch (_: Exception) { text(404, "Not found") }
    }

    /* ---------- streams and provider API ---------- */
    private fun fetchUA(url: String, range: String? = null): OkResponse {
        val host = Ua.host(url)
        val order = Ua.order(host)
        var last: OkResponse? = null
        for ((i, ua) in order.withIndex()) {
            last?.close()
            val b = Request.Builder().url(url).header("User-Agent", ua).header("Accept", "*/*")
            if (range != null) b.header("Range", range)
            val r = Http.client.newCall(b.build()).execute()
            if (!Ua.rejected(r.code) || i == order.size - 1) { if (!Ua.rejected(r.code)) Ua.remember(host, ua); return r }
            last = r
        }
        return last!!
    }
    private fun proxify(u: String) = "/proxy?url=" + URLEncoder.encode(u, "UTF-8")
    private fun proxy(s: IHTTPSession): Response {
        val target = param(s, "url") ?: return text(400, "Missing url")
        if (!target.matches(Regex("^https?://.*", RegexOption.IGNORE_CASE))) return text(400, "Invalid url")
        val up = fetchUA(target, s.headers["range"])
        val ct = up.header("content-type") ?: ""
        val finalUrl = up.request.url.toString()
        val path = up.request.url.encodedPath.lowercase()
        if (!s.parameters.containsKey("raw") && (ct.contains("mpegurl", true) || path.endsWith(".m3u8"))) {
            val t = up.body?.string() ?: ""
            if (t.contains("#EXT-X-")) {
                val base = URI(finalUrl)
                val out = t.lines().joinToString("\n") { line ->
                    val l = line.trim()
                    when {
                        l.isEmpty() -> line
                        l.startsWith("#") -> Regex("URI=\"([^\"]+)\"").replace(line) { m -> "URI=\"" + proxify(base.resolve(m.groupValues[1]).toString()) + "\"" }
                        else -> try { proxify(base.resolve(l).toString()) } catch (_: Exception) { line }
                    }
                }
                return text(up.code, out, "application/vnd.apple.mpegurl").also { it.addHeader("cache-control", "no-store") }
            }
            return text(up.code, t, ct.ifEmpty { "text/plain" })
        }
        val bodyStream = up.body?.byteStream() ?: return text(up.code, "")
        val wrapped = object : FilterInputStream(bodyStream) { override fun close() { try { super.close() } finally { up.close() } } }
        val len = up.header("content-length")?.toLongOrNull()
        val r = if (len != null) newFixedLengthResponse(status(up.code), ct.ifEmpty { "application/octet-stream" }, wrapped, len)
            else newChunkedResponse(status(up.code), ct.ifEmpty { "application/octet-stream" }, wrapped)
        r.addHeader("cache-control", "no-store")
        up.header("content-range")?.let { r.addHeader("content-range", it) }
        up.header("accept-ranges")?.let { r.addHeader("accept-ranges", it) }
        return r
    }

    /* ---------- image cache ---------- */
    private val imgDir = File(cache, "img").apply { mkdirs() }
    private fun img(s: IHTTPSession): Response {
        val url = param(s, "url") ?: return text(400, "bad url")
        val id = sha1(url)
        val f = File(imgDir, id); val tf = File(imgDir, "$id.type")
        if (!f.exists() || !tf.exists()) {
            val r = Http.client.newCall(Request.Builder().url(url).header("User-Agent", "Mozilla/5.0 Lumen/2.0").header("Accept", "image/*").build()).execute()
            r.use {
                val type = (it.header("content-type") ?: "").substringBefore(';').trim()
                val bytes = it.body?.bytes()
                if (!it.isSuccessful || !type.startsWith("image/") || bytes == null || bytes.size > 3_000_000) return text(404, "no image")
                f.writeBytes(bytes); tf.writeText(type)
            }
        }
        val r = newFixedLengthResponse(Response.Status.OK, tf.readText(), f.inputStream(), f.length())
        r.addHeader("cache-control", "public, max-age=604800, immutable")
        r.addHeader("x-content-type-options", "nosniff")
        return r
    }

    /* ---------- profiles, sources, playlists ---------- */
    // Saving has a lock of its own. It used to share one with the logo list below, whose download can take many seconds:
    // a save made meanwhile waited for it, and was lost if the app closed first.
    private val stateLock = Any()
    private fun state(s: IHTTPSession): Response = synchronized(stateLock) {
        when (s.method) {
            Method.GET -> text(200, if (stateFile.exists()) stateFile.readText() else "null", "application/json")
            Method.PUT -> {
                val b = body(s, 60_000_000)
                JSONObject(b)
                val tmp = File(stateFile.path + ".tmp"); tmp.writeText(b); tmp.renameTo(stateFile)
                text(204, "")
            }
            else -> text(405, "")
        }
    }

    /* ---------- channel logos (iptv-org) ---------- */
    private val countryAlias = mapOf("GB" to "UK", "EN" to "UK", "ENG" to "UK", "USA" to "US", "SP" to "ES", "ESP" to "ES", "GER" to "DE", "DEU" to "DE", "FRA" to "FR", "ITA" to "IT", "POR" to "PT", "NOR" to "NO", "SWE" to "SE", "DEN" to "DK")
    private val quality = Regex("\\b(hd|fhd|uhd|sd|hq|lq|4k|8k|hevc|h ?265|h ?264|1080[pi]?|720p?|2160p|50fps|60fps|25fps|raw|vip|backup|bak|multi|multisub|vo|vose|orig|original|live|tv hd)\\b")
    private fun nameKey(name: String): Pair<String, String?> {
        var s = Normalizer.normalize(name, Normalizer.Form.NFKD).replace(Regex("\\p{M}"), "").lowercase()
        var country: String? = null
        Regex("^\\s*[\\[(|]?\\s*([a-z]{2,3})\\s*[\\])|:\\-•·⋅]+\\s*").find(s)?.let { country = it.groupValues[1].uppercase(); s = s.substring(it.range.last + 1) }
        if (country == null) Regex("[(\\[]\\s*([a-z]{2})\\s*[)\\]]\\s*$").find(s)?.let { country = it.groupValues[1].uppercase() }
        s = s.replace(Regex("\\([^)]*\\)|\\[[^\\]]*\\]"), " ").replace("&", " and ").replace("+", " plus ").replace(quality, " ").replace(Regex("[^a-z0-9]+"), "")
        return s to country?.let { countryAlias[it] ?: it }
    }
    @Volatile private var logoIndex: Map<String, List<Pair<String, String>>>? = null
    @Synchronized private fun logoIndex(): Map<String, List<Pair<String, String>>> {
        logoIndex?.let { return it }
        val f = File(cache, "logo-index.json")
        if (f.exists() && System.currentTimeMillis() - f.lastModified() < 7 * 86_400_000L) {
            val a = JSONArray(f.readText()); val m = HashMap<String, List<Pair<String, String>>>(a.length())
            for (i in 0 until a.length()) { val e = a.getJSONArray(i); val l = e.getJSONArray(1); m[e.getString(0)] = (0 until l.length()).map { l.getJSONArray(it).let { x -> x.getString(0) to x.getString(1) } } }
            return m.also { logoIndex = it }
        }
        data class Best(val url: String, val score: Double)
        val best = HashMap<String, Best>()
        fun open(u: String): JsonReader = JsonReader(InputStreamReader(Http.client.newCall(Request.Builder().url(u).build()).execute().body!!.byteStream()))
        open("https://iptv-org.github.io/api/logos.json").use { r ->
            r.beginArray()
            while (r.hasNext()) {
                var ch = ""; var url = ""; var feed = false; var inUse = false; var w = 0.0; var h = 0.0; var fmt = ""
                r.beginObject()
                while (r.hasNext()) when (r.nextName()) {
                    "channel" -> ch = r.nextString(); "url" -> url = r.nextString()
                    "feed" -> if (r.peek() == android.util.JsonToken.NULL) r.nextNull() else { r.nextString(); feed = true }
                    "in_use" -> inUse = r.nextBoolean(); "width" -> w = r.nextDouble(); "height" -> h = r.nextDouble()
                    "format" -> if (r.peek() == android.util.JsonToken.NULL) r.nextNull() else fmt = r.nextString()
                    else -> r.skipValue()
                }
                r.endObject()
                if (ch.isEmpty() || url.isEmpty()) continue
                val ratio = if (w > 0 && h > 0) w / h else 1.5
                val score = (if (feed) 0 else 100) + (if (inUse) 50 else 0) + minOf(w, 512.0) / 8 + (if (ratio in 0.9..3.2) 20 else 0) + (if (fmt == "PNG") 4 else 0)
                if ((best[ch]?.score ?: -1.0) < score) best[ch] = Best(url, score)
            }
        }
        val index = HashMap<String, MutableList<Pair<String, String>>>()
        open("https://iptv-org.github.io/api/channels.json").use { r ->
            r.beginArray()
            while (r.hasNext()) {
                var id = ""; var name = ""; var country = ""; var closed = false; val alts = ArrayList<String>()
                r.beginObject()
                while (r.hasNext()) when (r.nextName()) {
                    "id" -> id = r.nextString(); "name" -> name = r.nextString(); "country" -> country = r.nextString()
                    "closed" -> if (r.peek() == android.util.JsonToken.NULL) r.nextNull() else { r.skipValue(); closed = true }
                    "alt_names" -> { r.beginArray(); while (r.hasNext()) alts.add(r.nextString()); r.endArray() }
                    else -> r.skipValue()
                }
                r.endObject()
                val logo = best[id] ?: continue
                if (closed) continue
                for (n in listOf(name) + alts) {
                    val k = nameKey(n).first
                    if (k.length < 2) continue
                    val l = index.getOrPut(k) { ArrayList() }
                    if (l.none { it.first == country }) l.add(country to logo.url)
                }
            }
        }
        val out = JSONArray()
        for ((k, l) in index) out.put(JSONArray().put(k).put(JSONArray().apply { l.forEach { put(JSONArray().put(it.first).put(it.second)) } }))
        f.writeText(out.toString())
        return index.also { logoIndex = it }
    }
    private fun matchLogo(idx: Map<String, List<Pair<String, String>>>, name: String): String? {
        val (key, country) = nameKey(name)
        if (key.isEmpty()) return null
        val tries = listOf(key, key + "tv", key.removePrefix("channel"), key.replace(Regex("(tv|channel)$"), ""), key.replace(Regex("english$|international$"), ""), key.replace(Regex("\\d+$"), ""))
            .filter { it.length >= 2 }.distinct()
        if (country != null) for (k in tries) idx[k]?.firstOrNull { it.first == country }?.let { return it.second }
        for (k in tries) {
            if (k.length < 3) continue
            val l = idx[k] ?: continue
            if (country != null && k.length < 10 && l.size > 1) continue
            return (l.firstOrNull { it.first in setOf("US", "UK", "INT") } ?: l[0]).second
        }
        return null
    }
    private fun logos(s: IHTTPSession): Response {
        if (s.method != Method.POST) return text(403, "forbidden")
        val names = JSONObject(body(s, 8_000_000)).optJSONArray("names") ?: JSONArray()
        val idx = try { logoIndex() } catch (e: Exception) { return json(200, JSONObject().put("logos", JSONObject()).put("error", "logo database unavailable")) }
        val out = JSONObject()
        for (i in 0 until names.length()) { val n = names.getString(i); matchLogo(idx, n)?.let { out.put(n, it) } }
        return json(200, JSONObject().put("logos", out))
    }

    /* ---------- Team badges (TheSportsDB), same rules as server.js ---------- */
    private val badgeFile = File(cache, "badges.json")
    private val badges: JSONObject by lazy { try { JSONObject(badgeFile.readText()) } catch (_: Exception) { JSONObject() } }
    private val badgeQueue = java.util.concurrent.LinkedBlockingDeque<String>()
    private val badgeQueued = ConcurrentHashMap.newKeySet<String>()
    @Volatile private var badgeWorker: Thread? = null
    private fun badgeKey(n: String) = Normalizer.normalize(n.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").replace(Regex("\\s+"), " ").trim()
    private val clubWords = Regex("\\b(fc|cf|sc|ac|sl|scu|cd|ud|sv|afc|ssc|as|rc|ca|cp|fk|sk|nk|bk|if|ik|club|clube|de|da|do)\\b")
    private fun clubCore(n: String) = badgeKey(n).replace(clubWords, " ").replace(Regex("[^\\p{L}0-9]+"), "")
    private class Limited : Exception()
    private fun sportsDbSearch(q: String): JSONArray {
        val req = Request.Builder().url("https://www.thesportsdb.com/api/v1/json/123/searchteams.php?t=" + URLEncoder.encode(q, "UTF-8")).build()
        Http.client.newCall(req).execute().use { r ->
            val t = r.body?.string() ?: ""
            if (!r.isSuccessful || !t.startsWith("{")) throw Limited()
            return JSONObject(t).optJSONArray("teams") ?: JSONArray()
        }
    }
    private fun pickBadge(name: String, teams: JSONArray): String? {
        val core = clubCore(name)
        for (i in 0 until teams.length()) {
            val t = teams.optJSONObject(i) ?: continue
            val badge = t.optString("strBadge").takeIf { it.isNotBlank() && it != "null" } ?: continue
            val names = (listOf(t.optString("strTeam")) + t.optString("strTeamAlternate").split(",")).map { clubCore(it) }.filter { it.length >= 3 }
            if (names.any { x -> x == core || core.contains(x) || (x.contains(core) && core.length >= 5 && x.startsWith(core)) }) return badge
        }
        return null
    }
    private fun pumpBadges() {
        if (badgeWorker?.isAlive == true) return
        badgeWorker = Thread {
            while (true) {
                val name = badgeQueue.peekFirst() ?: break
                val tries = listOf(name, name.replace(Regex("\\b(fc|cf|sc|ac|sl|scu|cd|ud|sv|afc|ssc|fk|sk|nk)\\b\\.?", RegexOption.IGNORE_CASE), "").replace(Regex("\\s{2,}"), " ").trim())
                    .filter { it.isNotBlank() }.distinct()
                var url: String? = null; var limited = false
                for (q in tries) {
                    try { url = pickBadge(name, sportsDbSearch(q)) } catch (_: Limited) { limited = true; break } catch (_: Exception) {}
                    Thread.sleep(2500)
                    if (url != null) break
                }
                if (limited) { Thread.sleep(65_000); continue }
                badgeQueue.pollFirst(); badgeQueued.remove(name)
                synchronized(badges) {
                    badges.put(badgeKey(name), JSONObject().put("u", url ?: JSONObject.NULL).put("at", System.currentTimeMillis()))
                    try { badgeFile.writeText(badges.toString()) } catch (_: Exception) {}
                }
            }
        }.apply { isDaemon = true; start() }
    }
    private fun badgesApi(s: IHTTPSession): Response {
        if (s.method != Method.POST) return text(403, "forbidden")
        val arr = JSONObject(body(s, 200_000)).optJSONArray("names") ?: JSONArray()
        val out = JSONObject()
        var pending = 0
        for (i in 0 until minOf(arr.length(), 400)) {
            val n = arr.optString(i).takeIf { it.isNotBlank() && it.length < 60 } ?: continue
            val hit = synchronized(badges) { badges.optJSONObject(badgeKey(n)) }
            val u = hit?.optString("u")?.takeIf { hit.has("u") && !hit.isNull("u") }
            if (hit != null && (u != null || System.currentTimeMillis() - hit.optLong("at") < 30L * 86_400_000)) { out.put(n, u ?: JSONObject.NULL); continue }
            pending++
            if (badgeQueued.add(n)) badgeQueue.addLast(n)
        }
        if (pending > 0) pumpBadges()
        return json(200, JSONObject().put("badges", out).put("pending", pending))
    }

    /* ---------- TV guide (XMLTV) ---------- */
    private val epgDir = File(cache, "epg").apply { mkdirs() }
    private val epgLocks = ConcurrentHashMap<String, Any>()
    private fun xmltvTime(v: String?): Long {
        val m = Regex("^(\\d{4})(\\d{2})(\\d{2})(\\d{2})(\\d{2})(\\d{2})?\\s*([+-]\\d{4})?").find(v ?: "") ?: return 0
        val g = m.groupValues
        val c = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply { clear(); set(g[1].toInt(), g[2].toInt() - 1, g[3].toInt(), g[4].toInt(), g[5].toInt(), g[6].ifEmpty { "0" }.toInt()) }
        var t = c.timeInMillis
        if (g[7].isNotEmpty()) t -= (if (g[7][0] == '-') -1 else 1) * (g[7].substring(1, 3).toInt() * 60 + g[7].substring(3, 5).toInt()) * 60_000L
        return t
    }
    private fun epg(s: IHTTPSession): Response {
        val url = param(s, "url") ?: return text(400, "Missing url")
        val f = File(epgDir, sha1(url) + ".json")
        synchronized(epgLocks.getOrPut(url) { Any() }) {
            if (!f.exists() || System.currentTimeMillis() - f.lastModified() > 3 * 3_600_000L) f.writeText(buildEpg(url).toString())
        }
        return newFixedLengthResponse(Response.Status.OK, "application/json", f.inputStream(), f.length())
    }
    private fun buildEpg(url: String): JSONObject {
        val up = fetchUA(url)
        if (!up.isSuccessful) { up.close(); throw IllegalStateException("Guide file responded ${up.code}") }
        val now = System.currentTimeMillis(); val lo = now - 4 * 3_600_000L; val hi = now + 36 * 3_600_000L
        val names = JSONObject(); val progs = HashMap<String, MutableList<JSONArray>>(); var count = 0
        up.use {
            var input: InputStream = BufferedInputStream(it.body!!.byteStream(), 65536)
            input.mark(2)
            val b0 = input.read(); val b1 = input.read(); input.reset()
            if (b0 == 0x1f && b1 == 0x8b) input = BufferedInputStream(GZIPInputStream(input, 65536), 65536)
            val p = Xml.newPullParser()
            p.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
            p.setInput(input, null)
            var chId: String? = null; var chNames: JSONArray? = null
            var pCh: String? = null; var pStart = 0L; var pStop = 0L; var title = ""; var desc = ""
            var ev = p.eventType
            while (ev != XmlPullParser.END_DOCUMENT) {
                if (ev == XmlPullParser.START_TAG) when (p.name) {
                    "channel" -> { chId = p.getAttributeValue(null, "id"); chNames = JSONArray() }
                    "display-name" -> if (chId != null) chNames?.put(p.nextText().trim())
                    "programme" -> { pCh = p.getAttributeValue(null, "channel"); pStart = xmltvTime(p.getAttributeValue(null, "start")); pStop = xmltvTime(p.getAttributeValue(null, "stop")); title = ""; desc = "" }
                    "title" -> if (pCh != null && title.isEmpty()) title = p.nextText().trim()
                    "desc" -> if (pCh != null && desc.isEmpty()) desc = p.nextText().trim().take(300)
                }
                else if (ev == XmlPullParser.END_TAG) when (p.name) {
                    "channel" -> { chId?.let { id -> names.put(id, chNames) }; chId = null }
                    "programme" -> {
                        val ch = pCh
                        if (ch != null && title.isNotEmpty() && pStart > 0 && pStop > 0 && pStop >= lo && pStart <= hi) {
                            progs.getOrPut(ch) { ArrayList() }.add(JSONArray().put(pStart).put(pStop).put(title).put(desc)); count++
                        }
                        pCh = null
                    }
                }
                ev = p.next()
            }
        }
        val out = JSONObject()
        for ((k, l) in progs) out.put(k, JSONArray(l.sortedBy { it.getLong(0) }))
        Log.i("Lumen", "guide: $count programmes")
        return JSONObject().put("at", System.currentTimeMillis()).put("count", count).put("names", names).put("progs", out)
    }

    /* ---------- TMDB ---------- */
    private val tmdbDir = File(cache, "tmdb").apply { mkdirs() }
    private val tmdbPath = Regex("^/(search/(movie|tv|person)|trending/(all|movie|tv)/(day|week)|(movie|tv)/\\d+(/images|/videos|/credits|/aggregate_credits|/recommendations|/similar)?|person/\\d+(/combined_credits)?|search/company|discover/(movie|tv)|watch/providers/(movie|tv)|configuration)$")
    private fun tmdbKey(): String {
        try { if (stateFile.exists()) JSONObject(stateFile.readText()).optJSONObject("house")?.optString("tmdbKey")?.takeIf { it.isNotBlank() }?.let { return it.trim() } } catch (_: Exception) {}
        return baked.optString("tmdbKey").trim()
    }
    private fun tmdb(s: IHTTPSession): Response {
        val path = param(s, "path") ?: ""
        if (!tmdbPath.matches(path)) return text(400, "bad path")
        val key = param(s, "key") ?: tmdbKey()
        if (key.isBlank()) return json(401, JSONObject().put("error", "no key"))
        val qs = s.parameters.filterKeys { it != "path" && it != "key" }.toSortedMap()
        val v4 = key.startsWith("eyJ")
        val query = (qs.map { (k, v) -> "${URLEncoder.encode(k, "UTF-8")}=${URLEncoder.encode(v.firstOrNull() ?: "", "UTF-8")}" } + if (v4) emptyList() else listOf("api_key=$key")).joinToString("&")
        val f = File(tmdbDir, sha1(path + "?" + qs.toString()) + ".json")
        val ttl = when { path.startsWith("/trending") -> 6 * 3_600_000L; path.startsWith("/search") -> 3 * 86_400_000L; path.startsWith("/discover") -> 7 * 86_400_000L; else -> 14 * 86_400_000L }
        if (param(s, "key") == null && f.exists() && System.currentTimeMillis() - f.lastModified() < ttl) return text(200, f.readText(), "application/json")
        val b = Request.Builder().url("https://api.themoviedb.org/3$path?$query").header("Accept", "application/json")
        if (v4) b.header("Authorization", "Bearer $key")
        Http.client.newCall(b.build()).execute().use { r ->
            val t = r.body?.string() ?: ""
            if (r.isSuccessful && param(s, "key") == null) f.writeText(t)
            return text(r.code, t, "application/json")
        }
    }

    /* ---------- subtitles (OpenSubtitles) ---------- */
    private val subsDir = File(cache, "subs").apply { mkdirs() }
    private fun osRequest(path: String, post: String? = null): Request {
        val b = Request.Builder().url("https://api.opensubtitles.com/api/v1$path")
            .header("Api-Key", baked.optString("openSubtitlesKey")).header("User-Agent", "Lumen v2.0").header("Accept", "application/json")
        if (post != null) b.post(post.toRequestBody("application/json".toMediaType()))
        return b.build()
    }
    private fun subsSearch(s: IHTTPSession): Response {
        if (baked.optString("openSubtitlesKey").isBlank()) return json(401, JSONObject().put("error", "Subtitle search isn't set up in this build. You can still load a file."))
        val q = sortedMapOf<String, String>()
        q["languages"] = (param(s, "lang") ?: "en").lowercase().replace(Regex("[^a-z,-]"), "")
        val tmdb = param(s, "tmdb").orEmpty()
        if (param(s, "type") == "episode") {
            if (tmdb.isNotEmpty()) q["parent_tmdb_id"] = tmdb else q["query"] = param(s, "query").orEmpty()
            q["season_number"] = param(s, "season") ?: "1"; q["episode_number"] = param(s, "episode") ?: "1"; q["type"] = "episode"
        } else {
            if (tmdb.isNotEmpty()) q["tmdb_id"] = tmdb else { q["query"] = param(s, "query").orEmpty(); param(s, "year")?.takeIf { it.isNotBlank() }?.let { q["year"] = it } }
            q["type"] = "movie"
        }
        val qs = q.map { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }.joinToString("&")
        Http.client.newCall(osRequest("/subtitles?$qs")).execute().use { r ->
            val d = try { JSONObject(r.body?.string() ?: "{}") } catch (_: Exception) { JSONObject() }
            if (!r.isSuccessful) return json(r.code, JSONObject().put("error", d.optString("message", "OpenSubtitles answered ${r.code}")))
            val out = JSONArray()
            val data = d.optJSONArray("data") ?: JSONArray()
            for (i in 0 until data.length()) {
                val a = data.getJSONObject(i).optJSONObject("attributes") ?: continue
                val file = a.optJSONArray("files")?.optJSONObject(0) ?: continue
                out.put(JSONObject().put("id", file.optLong("file_id")).put("name", a.optString("release", file.optString("file_name")))
                    .put("lang", a.optString("language")).put("downloads", a.optInt("download_count"))
                    .put("hi", a.optBoolean("hearing_impaired")).put("forced", a.optBoolean("foreign_parts_only")).put("ai", a.optBoolean("ai_translated") || a.optBoolean("machine_translated")).put("trusted", a.optBoolean("from_trusted")))
            }
            return json(200, JSONObject().put("results", out))
        }
    }
    private fun subsFile(s: IHTTPSession): Response {
        val id = (param(s, "id") ?: "").filter { it.isDigit() }
        if (id.isEmpty()) return json(400, JSONObject().put("error", "missing id"))
        val f = File(subsDir, "$id.vtt")
        if (!f.exists()) {
            val link = Http.client.newCall(osRequest("/download", JSONObject().put("file_id", id.toLong()).put("sub_format", "webvtt").toString())).execute().use { r ->
                val d = try { JSONObject(r.body?.string() ?: "{}") } catch (_: Exception) { JSONObject() }
                if (!r.isSuccessful || !d.has("link")) return json(if (r.code == 200) 502 else r.code, JSONObject().put("error", d.optString("message", "OpenSubtitles answered ${r.code}")))
                d.getString("link")
            }
            Http.client.newCall(Request.Builder().url(link).build()).execute().use { r -> f.writeText(r.body?.string() ?: "") }
        }
        return text(200, f.readText(), "text/vtt; charset=utf-8")
    }
}
