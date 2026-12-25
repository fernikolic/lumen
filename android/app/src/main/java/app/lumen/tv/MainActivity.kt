package app.lumen.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import org.json.JSONObject

/**
 * Lumen on Android TV and Fire TV.
 * The UI is the same web app as on desktop, served from inside the APK by [LocalServer].
 * Video plays in Media3 ([NativePlayer]) underneath a transparent WebView; the page tells
 * the player where its picture belongs on screen.
 */
class MainActivity : Activity() {
    private lateinit var web: WebView
    private lateinit var player: NativePlayer
    private var server: LocalServer? = null

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        server = startServer()

        // The page ground from tokens.json (res/values/colors.xml is generated), so launch shows one black, not two.
        @Suppress("DEPRECATION")
        val root = FrameLayout(this).apply { setBackgroundColor(resources.getColor(R.color.ink)) }
        player = NativePlayer(this) { type, data -> emit(type, data) }
        root.addView(player.view, FrameLayout.LayoutParams(0, 0))

        web = WebView(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.useWideViewPort = true
            // The page asks for a 1280-wide viewport (web-compat.mjs); overview mode fits that width to the screen.
            settings.loadWithOverviewMode = true
            isFocusable = true
            isFocusableInTouchMode = true
            isVerticalScrollBarEnabled = false
            isHorizontalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            webViewClient = WebViewClient()
            webChromeClient = WebChromeClient()
            addJavascriptInterface(Bridge(), "LumenNative")
        }
        root.addView(web, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)

        // The page lays out at 1280 CSS pixels wide on any TV, the size the UI is designed for: its viewport tag says
        // so and overview mode (above) fits it to the screen. setInitialScale did nothing once the page had a viewport tag.
        web.post {
            web.loadUrl("http://127.0.0.1:$PORT/?tv")
            web.requestFocus()
        }
        hideSystemUi()
    }

    // One server for the whole app process. Reopened right after Back, Android creates the new screen
    // before the old one is destroyed; with a server per screen, the old one's shutdown took the page down.
    private fun startServer(): LocalServer? {
        shared?.takeIf { it.isAlive }?.let { return it }
        repeat(10) { attempt ->
            val srv = LocalServer(applicationContext, PORT)
            try { srv.start(); shared = srv; return srv } catch (e: java.io.IOException) {
                android.util.Log.w("Lumen", "local server start failed (try ${attempt + 1})", e)
                Thread.sleep(300)
            }
        }
        return null
    }

    private fun hideSystemUi() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY)
    }

    private fun emit(type: String, data: JSONObject) {
        web.post { web.evaluateJavascript("window.__lumenNative && __lumenNative('$type', $data)", null) }
    }

    private fun sendKey(key: String, code: Int) {
        // The page answers 1 when it took the key. If it never came up (no local server, a load error) nothing answers,
        // and Back then leaves the app, so nobody is left on a blank screen with a remote that does nothing.
        web.evaluateJavascript("window.__lumenKey ? (__lumenKey('$key', $code), 1) : 0") { r ->
            if (r != "1" && key == "Escape") finish()
        }
    }

    // Set by the page while the remote rests on a text field that isn't open for typing yet.
    @Volatile private var fieldArmed = false

    // No web.requestFocus() here: on a WebView that sends page focus back to the first button.
    private fun showKeyboard() {
        // A beat later, once the page has switched the field back to normal typing.
        web.postDelayed({ (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(web, 0) }, 120)
    }

    // Arrows and Select reach the page as ArrowUp/Enter by themselves. Back, Menu and the media keys need help.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        // Select on a text field never reaches the page (WebView keeps it), so open the field for typing from here.
        if (fieldArmed && (event.keyCode == KeyEvent.KEYCODE_DPAD_CENTER || event.keyCode == KeyEvent.KEYCODE_ENTER || event.keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER)) {
            if (event.action == KeyEvent.ACTION_UP) {
                fieldArmed = false
                web.evaluateJavascript("window.tvType && tvType()") { showKeyboard() }
            }
            return true
        }
        // Cheap remotes and gamepads send OK as the A button: treat them as the D-pad's OK.
        if (event.keyCode == KeyEvent.KEYCODE_BUTTON_A) {
            return dispatchKeyEvent(KeyEvent(event.downTime, event.eventTime, event.action, KeyEvent.KEYCODE_DPAD_CENTER, event.repeatCount, event.metaState, event.deviceId, event.scanCode, event.flags, event.source))
        }
        val name = when (event.keyCode) {
            // A held Back on an infrared remote repeats fast; one press should only ever go back one step.
            KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE, KeyEvent.KEYCODE_BUTTON_B -> if (event.repeatCount > 0) return true else "Escape"
            KeyEvent.KEYCODE_MENU -> "ContextMenu"
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PAUSE -> "MediaPlayPause"
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> "MediaFastForward"
            KeyEvent.KEYCODE_MEDIA_REWIND -> "MediaRewind"
            KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_MEDIA_PREVIOUS -> "ChannelUp"
            KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_MEDIA_NEXT -> "ChannelDown"
            else -> null
        } ?: return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN) sendKey(name, event.keyCode)
        return true
    }

    override fun onStop() {
        super.onStop()
        player.background()
    }

    override fun onStart() {
        super.onStart()
        player.foreground()
    }

    override fun onResume() {
        super.onResume()
        hideSystemUi()
    }

    override fun onDestroy() {
        player.release()
        // The server stays up for the next screen (see startServer); it ends with the process.
        web.destroy()
        super.onDestroy()
    }

    /** What the page can ask of Android. Calls arrive on a background thread. */
    inner class Bridge {
        @JavascriptInterface fun load(json: String) = runOnUiThread { player.load(JSONObject(json)) }
        @JavascriptInterface fun stop() = runOnUiThread { player.stop() }
        @JavascriptInterface fun resume() = runOnUiThread { player.resume() }
        @JavascriptInterface fun pause() = runOnUiThread { player.pause() }
        @JavascriptInterface fun seek(ms: Long) = runOnUiThread { player.seek(ms) }
        @JavascriptInterface fun setVolume(v: Float) = runOnUiThread { player.setVolume(v) }
        @JavascriptInterface fun setAudio(id: String) = runOnUiThread { player.setAudio(id) }
        @JavascriptInterface fun setRect(x: Double, y: Double, w: Double, h: Double, cssWidth: Double, visible: Boolean, fit: String) =
            runOnUiThread { player.place(x, y, w, h, web.width / cssWidth, visible, fit == "fit") }
        @JavascriptInterface fun exit() = runOnUiThread { finish() }
        // Android only opens its keyboard by itself for touches, so the page asks for it.
        @JavascriptInterface fun keyboard() = runOnUiThread { showKeyboard() }
        @JavascriptInterface fun field(on: Boolean) { fieldArmed = on }
    }

    companion object {
        const val PORT = 4747
        @Volatile private var shared: LocalServer? = null
    }
}
