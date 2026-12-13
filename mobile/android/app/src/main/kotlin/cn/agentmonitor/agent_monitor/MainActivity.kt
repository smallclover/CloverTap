package cn.agentmonitor.agent_monitor

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.annotation.Keep
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var nativeChannels: EngineChannels? = null
    private var galleryChannel: MethodChannel? = null
    private var systemBarsBehaviorBeforeGallery: Int? = null
    private var preserveEngine = false
    private var watchBridge: WatchBridge? = null
    private var pendingOpen: WatchOpen? = null
    internal var watchVisible = false
        private set

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingOpen = if (savedInstanceState == null) openNotification(intent)
            else savedInstanceState.getBundle(WatchNotifications.TARGET)?.let(WatchOpen::from)
        super.onCreate(savedInstanceState)
    }

    override fun onSaveInstanceState(state: Bundle) {
        pendingOpen?.let { state.putBundle(WatchNotifications.TARGET, it.bundle()) }
        super.onSaveInstanceState(state)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        openNotification(intent)?.let {
            pendingOpen = it
            watchBridge?.openAvailable()
        }
    }

    private fun openNotification(intent: Intent?): WatchOpen? =
        WatchNotifications.fromIntent(this, intent)?.also { consumeCompletion(this, it) }

    internal fun takeWatchOpen(): WatchOpen? = pendingOpen.also { pendingOpen = null }

    override fun onStart() {
        super.onStart()
        watchVisible = true
        if (pendingOpen != null) watchBridge?.openAvailable()
    }

    override fun onStop() {
        watchVisible = false
        super.onStop()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && systemBarsBehaviorBeforeGallery != null) setGalleryFullscreen(true)
    }

    private fun setGalleryFullscreen(fullscreen: Boolean) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val bars = WindowInsetsCompat.Type.statusBars() or WindowInsetsCompat.Type.navigationBars()
        if (fullscreen) {
            if (systemBarsBehaviorBeforeGallery == null) {
                systemBarsBehaviorBeforeGallery = controller.systemBarsBehavior
            }
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(bars)
        } else {
            val previousBehavior = systemBarsBehaviorBeforeGallery ?: return
            controller.show(bars)
            controller.systemBarsBehavior = previousBehavior
            systemBarsBehaviorBeforeGallery = null
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == WatchBridge.PERMISSION) watchBridge?.permissionResult()
    }
    @Keep
    private external fun initIrohNetwork(context: Context)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        try {
            System.loadLibrary("clover_iroh")
            initIrohNetwork(applicationContext)
        } catch (_: UnsatisfiedLinkError) {
            // Local access remains available when the native transport is absent.
        }
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "clovertap/card_album_stage", CardAlbumStageFactory(),
        )
        galleryChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "clovertap/gallery_fullscreen",
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "setFullscreen" -> {
                        setGalleryFullscreen(call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        val old = retained?.takeIf { it.engine === flutterEngine }
        nativeChannels = old ?: EngineChannels(applicationContext, flutterEngine)
        retained = null
        preserveEngine = false
        watchBridge = nativeChannels?.watch
        watchBridge?.activity = this
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = retained?.engine

    override fun shouldDestroyEngineWithHost(): Boolean =
        !preserveEngine && !WatchService.startingOrActive

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        setGalleryFullscreen(false)
        galleryChannel?.setMethodCallHandler(null)
        galleryChannel = null
        val channels = nativeChannels
        watchBridge?.detach(this)
        watchBridge = null
        preserveEngine = WatchService.startingOrActive
        if (preserveEngine) retained = channels else channels?.dispose()
        nativeChannels = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private var retained: EngineChannels? = null
        internal fun releaseDetachedWatch() {
            val detached = retained ?: return
            // Allow the pending channel response to complete before disposing its messenger.
            Handler(Looper.getMainLooper()).postDelayed({
                if (retained === detached && !WatchService.startingOrActive) {
                    retained = null
                    detached.dispose()
                    detached.engine.destroy()
                }
            }, 1000)
        }
    }
}

/** These channels also serve Dart while Android has destroyed the Activity's UI. */
private class EngineChannels(context: Context, val engine: FlutterEngine) : EventChannel.StreamHandler {
    private val messenger = engine.dartExecutor.binaryMessenger
    val watch = WatchBridge(context, MethodChannel(messenger, "clovertap/notifications"))
    private val network = EventChannel(messenger, "clovertap/network")
    private val pairingChannel = MethodChannel(messenger, "clovertap/pairing")
    private val iconChannel = MethodChannel(messenger, "clovertap/app_icon")
    private val handler = Handler(Looper.getMainLooper())
    private val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private var callback: ConnectivityManager.NetworkCallback? = null

    init {
        network.setStreamHandler(this)
        pairingChannel.setMethodCallHandler(PairingIdentity)
        val icons = LauncherIcons(context)
        iconChannel.setMethodCallHandler(icons)
        try {
            icons.current()
        } catch (failure: RuntimeException) {
            android.util.Log.w("CloverTap", "Could not reconcile launcher icons", failure)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        val listener = object : ConnectivityManager.NetworkCallback() {
            private var last: String? = null
            fun publish() {
                handler.post {
                    if (callback !== this) return@post
                    val current = connectivity.activeNetwork
                    val links = current?.let(connectivity::getLinkProperties)
                    if (current != null && links == null) return@post
                    val capabilities = current?.let(connectivity::getNetworkCapabilities)
                    val cellularOnly = capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true &&
                        !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                        !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) &&
                        !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
                    val snapshot = if (current == null) "" else listOf(
                        current.networkHandle,
                        cellularOnly,
                        links?.interfaceName,
                        links?.linkAddresses?.map { it.toString() }?.sorted(),
                        links?.routes?.filter { it.isDefaultRoute }?.map { it.toString() }?.sorted()
                    ).joinToString("|")
                    if (snapshot != last) {
                        last = snapshot
                        events.success(mapOf("key" to snapshot, "cellularOnly" to cellularOnly))
                    }
                }
            }
            override fun onAvailable(network: Network) = publish()
            override fun onLost(network: Network) = publish()
            override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) = publish()
            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) = publish()
        }
        callback = listener
        connectivity.registerDefaultNetworkCallback(listener)
        listener.publish()
    }

    override fun onCancel(arguments: Any?) {
        callback?.let { connectivity.unregisterNetworkCallback(it) }
        callback = null
    }

    fun dispose() {
        pairingChannel.setMethodCallHandler(null)
        watch.dispose()
        iconChannel.setMethodCallHandler(null)
        network.setStreamHandler(null)
        onCancel(null)
    }
}
