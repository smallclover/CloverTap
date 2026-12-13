package cn.agentmonitor.agent_monitor

import android.content.Context
import android.graphics.Color
import android.view.View
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.io.IOException

internal class CardAlbumStageFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CardAlbumStage(context, args as? String)
}

private class CardAlbumStage(context: Context, card: String?) : PlatformView {
    private val root = FrameLayout(context)
    private var webView: WebView? = null

    init {
        if (card in cards) {
            try {
                attachStage(context, "$origin/stage.html?card=$card")
            } catch (error: RuntimeException) {
                // Some devices have the system WebView disabled or unavailable.
                android.util.Log.w("CloverTap", "Card stage unavailable", error)
                destroyWebView()
                root.visibility = View.GONE
            }
        }
    }

    private fun attachStage(context: Context, stageUrl: String) {
        val stage = WebView(context)
        webView = stage
        stage.setBackgroundColor(Color.TRANSPARENT)
        stage.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        stage.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            setSupportZoom(false)
        }
        stage.isHorizontalScrollBarEnabled = false
        stage.isVerticalScrollBarEnabled = false
        stage.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                request.url.toString() != stageUrl

            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest,
            ): WebResourceResponse {
                val uri = request.url
                val file = uri.encodedPath?.removePrefix("/").orEmpty()
                if (request.method == "GET" && uri.scheme == "https" &&
                    uri.encodedAuthority == host && file.matches(assetName)) {
                    val mime = when {
                        file.endsWith(".js") -> "application/javascript"
                        file.endsWith(".webp") -> "image/webp"
                        else -> "text/html"
                    }
                    try {
                        return WebResourceResponse(
                            mime, if (mime == "image/webp") null else "UTF-8",
                            context.assets.open("flutter_assets/assets/card_album/$file"),
                        )
                    } catch (_: IOException) {
                        // Never fall through to the network.
                    }
                }
                return WebResourceResponse(
                    "text/plain", "UTF-8", 404, "Not Found", emptyMap(),
                    ByteArrayInputStream(byteArrayOf()),
                )
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                destroyWebView()
                root.visibility = View.GONE
                return true
            }
        }
        root.addView(stage, FrameLayout.LayoutParams(-1, -1))
        stage.loadUrl(stageUrl)
    }

    override fun getView(): View = root

    private fun destroyWebView() {
        val stage = webView ?: return
        webView = null
        root.removeView(stage)
        stage.destroy()
    }

    override fun dispose() = destroyWebView()

    companion object {
        private const val host = "card-album.invalid"
        private const val origin = "https://$host"
        private val cards = setOf("claude", "gemini", "deepseek")
        private val assetName = Regex(
            """stage\.html|(?:sar_webgl|specials|stage)\.js|(?:claude|gemini|deepseek)-(?:special|bg|mid|fg|map|spec)\.webp""",
        )
    }
}
