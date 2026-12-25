package app.lumen.tv

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import org.json.JSONArray
import org.json.JSONObject

/**
 * Hardware playback with Media3: HLS, MPEG-TS, MP4 and MKV, with H.264/HEVC video and the TV's
 * own AC-3/E-AC-3 decoding. IPTV panels often only accept certain player apps, so a refused
 * stream is retried with the next user agent, and the one that works is remembered per host.
 */
@OptIn(UnstableApi::class)
class NativePlayer(private val ctx: Context, private val emit: (String, JSONObject) -> Unit) {
    val view = PlayerView(ctx).apply {
        useController = false
        setShutterBackgroundColor(android.graphics.Color.BLACK)
        setKeepContentOnPlayerReset(false)
        visibility = android.view.View.INVISIBLE
        isFocusable = false
    }
    private val main = Handler(Looper.getMainLooper())
    private var exo: ExoPlayer? = null
    private var req: JSONObject? = null
    private var uaIndex = 0
    private var started = false
    private var volume = 1f
    // Set while the app is in the background: where to pick a film back up, and whether to play.
    private var resumeAt = -1L
    private var resumePlaying = true

    private val ticker = object : Runnable {
        override fun run() {
            val p = exo ?: return
            emit("timeupdate", times(p))
            main.postDelayed(this, 500)
        }
    }

    private fun times(p: ExoPlayer) = JSONObject().apply {
        put("t", p.currentPosition / 1000.0)
        val d = p.duration
        put("live", p.isCurrentMediaItemLive || d == C.TIME_UNSET)
        if (d != C.TIME_UNSET) put("d", d / 1000.0)
        put("buf", p.bufferedPosition / 1000.0)
    }

    fun load(r: JSONObject) {
        stop()
        req = r
        uaIndex = 0
        start()
    }

    private fun start() {
        val r = req ?: return
        val url = r.getString("url")
        val host = Ua.host(url)
        val agents = Ua.order(host)
        val agent = agents[uaIndex.coerceAtMost(agents.size - 1)]
        val http = OkHttpDataSource.Factory(Http.client).setUserAgent(agent)
        val type = r.optString("type")
        val item = MediaItem.Builder().setUri(Uri.parse(url)).apply {
            if (type == "hls") setMimeType(MimeTypes.APPLICATION_M3U8)
        }.build()
        val source: MediaSource = if (type == "hls") {
            HlsMediaSource.Factory(http).setAllowChunklessPreparation(true).createMediaSource(item)
        } else {
            val extractors = DefaultExtractorsFactory()
                .setTsExtractorFlags(DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES or DefaultTsPayloadReaderFactory.FLAG_DETECT_ACCESS_UNITS)
                .setConstantBitrateSeekingEnabled(true)
            ProgressiveMediaSource.Factory(http, extractors).createMediaSource(item)
        }
        val renderers = DefaultRenderersFactory(ctx).setEnableDecoderFallback(true)
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER)
        val p = ExoPlayer.Builder(ctx, renderers).build()
        exo = p
        started = false
        view.player = p
        p.volume = volume
        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                when (state) {
                    Player.STATE_BUFFERING -> emit("waiting", JSONObject())
                    Player.STATE_READY -> {
                        if (!started) {
                            started = true
                            Ua.remember(host, agent)
                            emit("loadedmetadata", times(p))
                            emit("canplay", times(p))
                        }
                    }
                    Player.STATE_ENDED -> emit("ended", times(p))
                    else -> {}
                }
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying) { emit("playing", times(p)); main.removeCallbacks(ticker); main.post(ticker) }
                else if (p.playbackState == Player.STATE_READY && !p.playWhenReady) emit("pause", times(p))
            }
            override fun onTracksChanged(tracks: Tracks) { emit("tracks", audioJson(tracks)) }
            override fun onVideoSizeChanged(size: VideoSize) {
                emit("resize", JSONObject().put("w", size.width).put("h", size.height))
            }
            override fun onPlayerError(error: PlaybackException) {
                val code = httpCode(error)
                // Refused before anything played: try the next player identity.
                if (!started && code != null && Ua.rejected(code) && uaIndex < agents.size - 1) {
                    uaIndex++
                    release(keepRequest = true)
                    start()
                    return
                }
                val msg = when {
                    code != null -> null
                    error.errorCode == PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED ||
                        error.errorCode == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED -> "This TV can't decode this stream's video or audio format."
                    error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED -> "Couldn't reach your provider. Check the TV's internet connection."
                    error.errorCode == PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED -> "This file's format isn't supported."
                    // Anything else: say it in plain words. The player's own name for the fault ("Failed runtime check") means nothing on a sofa.
                    else -> {
                        android.util.Log.w("Lumen", "player error ${error.errorCodeName}", error)
                        "This stream didn't start. Try again, or pick another one."
                    }
                }
                emit("error", JSONObject().apply { if (code != null) put("code", code); if (msg != null) put("msg", msg) })
            }
        })
        p.setMediaSource(source)
        if (resumeAt >= 0) p.seekTo(resumeAt)
        p.prepare()
        p.playWhenReady = resumePlaying
        resumeAt = -1L; resumePlaying = true
    }

    private fun httpCode(e: Throwable?): Int? {
        var c: Throwable? = e
        while (c != null) {
            if (c is HttpDataSource.InvalidResponseCodeException) return c.responseCode
            c = c.cause
        }
        return null
    }

    /** The stream's audio tracks for the page's menu; ids are "group:track". */
    private fun audioJson(t: Tracks): JSONObject {
        val list = JSONArray()
        t.groups.forEachIndexed { gi, g ->
            if (g.type != C.TRACK_TYPE_AUDIO) return@forEachIndexed
            for (ti in 0 until g.length) {
                if (!g.isTrackSupported(ti)) continue
                val f = g.getTrackFormat(ti)
                list.put(JSONObject().put("id", "$gi:$ti").put("lang", f.language ?: "").put("label", f.label ?: "")
                    .put("ch", f.channelCount).put("on", g.isTrackSelected(ti)))
            }
        }
        return JSONObject().put("audio", list)
    }
    fun setAudio(id: String) {
        val p = exo ?: return
        val parts = id.split(":").mapNotNull { it.toIntOrNull() }
        if (parts.size != 2) return
        val g = p.currentTracks.groups.getOrNull(parts[0]) ?: return
        if (g.type != C.TRACK_TYPE_AUDIO || parts[1] >= g.length) return
        p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
            .setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, parts[1])).build()
    }

    fun resume() { exo?.playWhenReady = true; exo?.let { emit("play", times(it)) } }
    fun pause() { exo?.playWhenReady = false }
    fun seek(ms: Long) { exo?.seekTo(ms) }
    fun setVolume(v: Float) { volume = v; exo?.volume = v }
    /**
     * App sent to the background (Home button, another app). Drop the connection entirely instead of
     * pausing: a paused stream can keep the provider connection open, and on a one-screen account that
     * blocks every other device. Films remember their spot and come back paused there.
     */
    fun background() {
        val p = exo ?: return
        val vod = req?.optBoolean("vod") == true
        resumeAt = if (vod) p.currentPosition else -1L
        resumePlaying = !vod
        release(keepRequest = true)
        // Close idle keep-alive sockets too, so the provider sees this device leave.
        Thread { Http.client.connectionPool.evictAll() }.start()
        if (vod) emit("pause", JSONObject().put("t", resumeAt / 1000.0))
    }
    /** Back in front: reconnect what was playing (live starts again, a film waits paused). */
    fun foreground() { if (req != null && exo == null) start() }

    fun stop() { release(keepRequest = false) }
    private fun release(keepRequest: Boolean) {
        main.removeCallbacks(ticker)
        exo?.let { view.player = null; it.release() }
        exo = null
        if (!keepRequest) { req = null; view.visibility = android.view.View.INVISIBLE }
    }
    fun release() = stop()

    /** Put the picture where the page's video box is (CSS pixels times [scale]). */
    fun place(x: Double, y: Double, w: Double, h: Double, scale: Double, visible: Boolean, fit: Boolean) {
        val lp = (view.layoutParams as? FrameLayout.LayoutParams) ?: FrameLayout.LayoutParams(0, 0)
        lp.width = (w * scale).toInt().coerceAtLeast(1)
        lp.height = (h * scale).toInt().coerceAtLeast(1)
        lp.leftMargin = 0; lp.topMargin = 0
        view.layoutParams = lp
        view.translationX = (x * scale).toFloat()
        view.translationY = (y * scale).toFloat()
        view.resizeMode = if (fit) AspectRatioFrameLayout.RESIZE_MODE_FIT else AspectRatioFrameLayout.RESIZE_MODE_ZOOM
        view.visibility = if (visible && exo != null) android.view.View.VISIBLE else android.view.View.INVISIBLE
    }
}
