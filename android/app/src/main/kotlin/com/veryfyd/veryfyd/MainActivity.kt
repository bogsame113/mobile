package com.veryfyd.veryfyd

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import com.baseflow.permissionhandler.PermissionHandlerPlugin
import com.antonkarpenko.ffmpegkit.FFmpegKitFlutterPlugin
import com.example.image_gallery_saver_plus.ImageGallerySaverPlusPlugin
import com.fluttercandies.photo_manager.PhotoManagerPlugin
import com.tekartik.sqflite.SqflitePlugin
import dev.fluttercommunity.plus.device_info.DeviceInfoPlusPlugin
import dev.fluttercommunity.plus.packageinfo.PackageInfoPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import io.flutter.plugins.flutter_plugin_android_lifecycle.FlutterAndroidLifecyclePlugin
import io.flutter.plugins.imagepicker.ImagePickerPlugin
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin
import io.flutter.plugins.urllauncher.UrlLauncherPlugin
import io.flutter.plugins.videoplayer.VideoPlayerPlugin
import java.lang.ref.WeakReference
import xyz.justsoft.video_thumbnail.VideoThumbnailPlugin

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // A link waiting for this activity: plugins (app_links) read it from the
        // intent while super.onCreate attaches them. It replaces an app-icon
        // intent (DeepLinkActivity's own start), a link intent (a task an older
        // version opened from a link) or whatever intent a recreated activity
        // started with (DeepLinkActivity brought its task forward); a fresh
        // notification tap keeps its own intent.
        if (savedInstanceState != null || canTakePendingLink(intent)) {
            takePendingLink()?.let { intent = it }
        }
        super.onCreate(savedInstanceState)
        live = WeakReference(this)
    }

    override fun onDestroy() {
        if (live?.get() === this) live = null
        super.onDestroy()
    }

    /** Gives this activity [link] the way Android delivers a new intent. */
    fun deliverLink(link: Intent) = onNewIntent(link)

    companion object {
        private var live: WeakReference<MainActivity>? = null

        /**
         * Set by DeepLinkActivity when no MainActivity is running, for the next
         * one created. Dropped after [PENDING_LINK_MS], so a link that never
         * found its MainActivity cannot open much later in another flow; that
         * includes a restored task whose MainActivity is only recreated after
         * the user leaves a screen above it, more than a minute later.
         */
        var pendingLink: Intent? = null
            set(value) {
                field = value
                if (value != null) pendingLinkAt = SystemClock.elapsedRealtime()
            }
        private var pendingLinkAt = 0L
        private const val PENDING_LINK_MS = 60_000L

        private fun hasPendingLink(): Boolean =
            pendingLink != null && SystemClock.elapsedRealtime() - pendingLinkAt <= PENDING_LINK_MS

        private fun canTakePendingLink(intent: Intent?): Boolean = when (intent?.action) {
            Intent.ACTION_VIEW -> true
            // Launchers may add extras of their own; a notification tap carries
            // Firebase's (google.* / gcm.*).
            Intent.ACTION_MAIN ->
                intent.hasCategory(Intent.CATEGORY_LAUNCHER) &&
                    intent.extras?.keySet().orEmpty().none {
                        it.startsWith("google.") || it.startsWith("gcm.")
                    }
            else -> false
        }

        private fun takePendingLink(): Intent? {
            val link = pendingLink.takeIf { hasPendingLink() }
            pendingLink = null
            return link
        }

        /** The MainActivity alive in this process, for DeepLinkActivity to hand links to. */
        val current: MainActivity?
            get() = live?.get()?.takeUnless { it.isFinishing || it.isDestroyed }

        /**
         * Whether a MainActivity is not yet destroyed. When it cannot take a link
         * (closing, or its task swiped away), another one now would be a second
         * engine.
         */
        val alive: Boolean
            get() = live?.get()?.isDestroyed == false

        /** What the launcher sends when the app icon is tapped. */
        fun launcherIntent(context: Context): Intent =
            Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setComponent(ComponentName(context, MainActivity::class.java))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        try {
            GeneratedPluginRegistrant.registerWith(flutterEngine)
        } catch (throwable: Throwable) {
            Log.e(
                "MainActivity",
                "Generated plugin registration failed. Falling back to safe registration.",
                throwable,
            )
            registerPluginsSafely(flutterEngine)
        }
        registerFaceFocusChannel(flutterEngine)
    }

    /**
     * `veryfyd/face_focus`: where the face is in a picture file, so the profile
     * photo can be cropped around it.
     */
    private fun registerFaceFocusChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "veryfyd/face_focus")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "detect" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "path is required", null)
                            return@setMethodCallHandler
                        }
                        runDetection(result) { FaceFocusDetector.detect(path) }
                    }
                    "detectFrame" -> {
                        val pixels = call.argument<ByteArray>("pixels")
                        val width = call.argument<Int>("width")
                        val height = call.argument<Int>("height")
                        if (pixels == null || width == null || height == null) {
                            result.error("bad_args", "pixels, width and height are required", null)
                            return@setMethodCallHandler
                        }
                        runDetection(result) { FaceFocusDetector.detectFrame(pixels, width, height) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Runs [detect] off the main thread and answers on it. */
    private fun runDetection(result: MethodChannel.Result, detect: () -> Any?) {
        Thread {
            try {
                val answer = detect()
                runOnUiThread { result.success(answer) }
            } catch (throwable: Throwable) {
                runOnUiThread { result.error("detect_failed", throwable.message, null) }
            }
        }.start()
    }

    private fun registerPluginsSafely(flutterEngine: FlutterEngine) {
        val plugins = flutterEngine.plugins

        safeRegister("device_info_plus") { plugins.add(DeviceInfoPlusPlugin()) }
        safeRegister("ffmpeg_kit_flutter_new") { plugins.add(FFmpegKitFlutterPlugin()) }
        safeRegister("flutter_plugin_android_lifecycle") {
            plugins.add(FlutterAndroidLifecyclePlugin())
        }
        safeRegister("image_gallery_saver_plus") { plugins.add(ImageGallerySaverPlusPlugin()) }
        safeRegister("image_picker_android") { plugins.add(ImagePickerPlugin()) }
        safeRegister("package_info_plus") { plugins.add(PackageInfoPlugin()) }
        safeRegister("permission_handler_android") { plugins.add(PermissionHandlerPlugin()) }
        safeRegister("photo_manager") { plugins.add(PhotoManagerPlugin()) }
        safeRegister("shared_preferences_android") { plugins.add(SharedPreferencesPlugin()) }
        safeRegister("sqflite_android") { plugins.add(SqflitePlugin()) }
        safeRegister("url_launcher_android") { plugins.add(UrlLauncherPlugin()) }
        safeRegister("video_player_android") { plugins.add(VideoPlayerPlugin()) }
        safeRegister("video_thumbnail") { plugins.add(VideoThumbnailPlugin()) }
    }

    private inline fun safeRegister(name: String, block: () -> Unit) {
        try {
            block()
        } catch (throwable: Throwable) {
            Log.e("MainActivity", "Failed to register plugin: $name", throwable)
        }
    }
}
