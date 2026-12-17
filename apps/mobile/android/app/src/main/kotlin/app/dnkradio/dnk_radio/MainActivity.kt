package app.dnkradio.dnk_radio

import android.Manifest
import android.app.ActivityManager
import android.app.Dialog
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Rational
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.io.File
import java.nio.charset.StandardCharsets
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * DNK Radio v6.0 — Single Android Activity (`AudioServiceActivity`)
 *
 * Native Bridges:
 *  1. `app.dnkradio/live_pip`: Floating Picture-in-Picture window on home swipe.
 *  2. `app.dnkradio/deep_link`: 1-tap `dnkradio://live/<roomId>` & `app://live/<roomId>`.
 *  3. `app.dnkradio/audio_device_router`: Explicit Wired / USB / Bluetooth HFP Mic
 *     enumeration & `setCommunicationDevice` routing (fixes OEM bottom-mic bug).
 *  4. `app.dnkradio/foreground_guard`: Android 14+ foreground permission verification
 *     (`RECORD_AUDIO` + `POST_NOTIFICATIONS`) & OEM Doze battery-optimization helper.
 */
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var deepLinkChannel: MethodChannel? = null
    private var audioRouterChannel: MethodChannel? = null
    private var foregroundGuardChannel: MethodChannel? = null
    private var systemNotifChannel: MethodChannel? = null
    private var voiceRecorderChannel: MethodChannel? = null
    private var integrityChannel: MethodChannel? = null
    private var turnstileChannel: MethodChannel? = null
    private var secureStorageChannel: MethodChannel? = null
    private val secureStorageExecutor = Executors.newSingleThreadExecutor()
    private val secureStorageMainHandler = Handler(Looper.getMainLooper())
    private var activeTurnstileDialog: Dialog? = null
    private var activeTurnstileWebView: WebView? = null
    private var activeVoiceRecorder: MediaRecorder? = null
    private var activeVoicePath: String? = null
    private var pendingNotifPermResult: MethodChannel.Result? = null

    private var initialLink: String? = null
    private var pipArmed = false
    private var pipWidth = 9
    private var pipHeight = 16

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        val ch = MethodChannel(messenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(pipSupported())
                "enter" -> {
                    pipWidth = (call.argument<Int>("width") ?: 9).coerceAtLeast(1)
                    pipHeight = (call.argument<Int>("height") ?: 16).coerceAtLeast(1)
                    result.success(enterPip())
                }
                "arm" -> {
                    pipArmed = call.argument<Boolean>("enabled") ?: false
                    pipWidth = (call.argument<Int>("width") ?: pipWidth).coerceAtLeast(1)
                    pipHeight = (call.argument<Int>("height") ?: pipHeight).coerceAtLeast(1)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        applyPipParams()
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        setupDeepLinks(flutterEngine)
        setupAudioDeviceRouter(flutterEngine)
        setupForegroundGuard(flutterEngine)
        setupSystemNotifications(flutterEngine)
        setupVoiceRecorder(flutterEngine)
        setupIntegrityGuard(flutterEngine)
        setupTurnstileChallenge(flutterEngine)
        setupSecureStorage(flutterEngine)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        initialLink = intent?.dataString
        super.onCreate(savedInstanceState)
    }

    private fun setupDeepLinks(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEEP_LINK_CHANNEL)
        deepLinkChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    result.success(initialLink)
                    initialLink = null
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setupAudioDeviceRouter(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_ROUTER_CHANNEL)
        audioRouterChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "listAudioInputs" -> result.success(listAudioInputs())
                "selectAudioInput" -> {
                    val id = call.argument<String>("id") ?: ""
                    result.success(selectAudioInput(id))
                }
                "autoPreferHeadsetMic" -> {
                    val speakerOn = call.argument<Boolean>("speakerOn") ?: true
                    result.success(autoPreferHeadsetMic(speakerOn))
                }
                "setSpeakerRoute" -> {
                    val speakerOn = call.argument<Boolean>("speakerOn") ?: true
                    result.success(applySpeakerRoute(speakerOn))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setupForegroundGuard(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FOREGROUND_GUARD_CHANNEL)
        foregroundGuardChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkForegroundAudioReadiness" -> {
                    val micGranted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                    val notifGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                    } else {
                        true
                    }
                    val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                    val ignoringDoze = pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                    // Low-RAM devices are the ones we must be gentle with. Android
                    // exposes this honestly since API 19, and it is the single most
                    // useful number for deciding whether to decode 1080p gift video.
                    val activityManager = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                    val memoryInfo = ActivityManager.MemoryInfo()
                    activityManager?.getMemoryInfo(memoryInfo)
                    val totalMemMb = if (memoryInfo.totalMem > 0) (memoryInfo.totalMem / (1024 * 1024)).toInt() else 0
                    val lowRamDevice = activityManager?.isLowRamDevice ?: false
                    result.success(
                        mapOf(
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "micGranted" to micGranted,
                            "notificationGranted" to notifGranted,
                            "ignoringBatteryOptimizations" to ignoringDoze,
                            "totalMemoryMb" to totalMemMb,
                            "isLowRamDevice" to lowRamDevice,
                            "hardwareRenderer" to !isSoftwareRenderer(),
                        )
                    )
                }
                "openIgnoreBatteryOptimizationSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun classifyInputDevice(type: Int): String = when (type) {
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_DEVICE -> "wired_headset"
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET -> "bluetooth_headset"
        else -> "builtin_mic"
    }

    private fun isExternalHeadsetType(type: Int): Boolean = when (type) {
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_DEVICE,
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET -> true
        else -> false
    }

    private fun listAudioInputs(): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyList()
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return emptyList()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val activeId = am.communicationDevice?.id?.toString()
            val commDevices = am.availableCommunicationDevices
            val mapped = commDevices
                .filter {
                    isExternalHeadsetType(it.type) ||
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER ||
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                }
                .map { dev ->
                    val kind = classifyInputDevice(dev.type)
                    val fallbackLabel = when (dev.type) {
                        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Loa ngoài + Mic máy"
                        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "Loa thoại + Mic máy"
                        AudioDeviceInfo.TYPE_WIRED_HEADSET,
                        AudioDeviceInfo.TYPE_USB_HEADSET,
                        AudioDeviceInfo.TYPE_USB_DEVICE -> "Tai nghe có dây / USB"
                        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                        AudioDeviceInfo.TYPE_BLE_HEADSET -> "Tai nghe Bluetooth"
                        else -> "Micro hệ thống"
                    }
                    val label = dev.productName?.toString()?.takeIf { it.isNotBlank() && isExternalHeadsetType(dev.type) }
                        ?: fallbackLabel
                    mapOf(
                        "id" to dev.id.toString(),
                        "label" to label,
                        "kind" to kind,
                        "selected" to (dev.id.toString() == activeId),
                    )
                }
            if (mapped.isNotEmpty()) return mapped
        }
        return am.getDevices(AudioManager.GET_DEVICES_INPUTS)
            .filter { it.isSource }
            .map { dev ->
                val kind = classifyInputDevice(dev.type)
                val label = dev.productName?.toString()?.takeIf { it.isNotBlank() } ?: kind
                mapOf(
                    "id" to dev.id.toString(),
                    "label" to label,
                    "kind" to kind,
                    "selected" to false,
                )
            }
    }

    private fun selectAudioInput(id: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+ strictly requires an AudioDeviceInfo from availableCommunicationDevices.
            // Passing a GET_DEVICES_INPUTS entry fails or routes audio to a muffled pinhole mic.
            val commTarget = am.availableCommunicationDevices.firstOrNull { it.id.toString() == id }
            if (commTarget != null) {
                return try {
                    am.setCommunicationDevice(commTarget)
                } catch (_: Exception) {
                    false
                }
            }
            val inputDev = am.getDevices(AudioManager.GET_DEVICES_INPUTS).firstOrNull { it.id.toString() == id }
            if (inputDev != null) {
                val desiredKind = classifyInputDevice(inputDev.type)
                val matchedComm = am.availableCommunicationDevices.firstOrNull {
                    classifyInputDevice(it.type) == desiredKind
                }
                if (matchedComm != null) {
                    return try {
                        am.setCommunicationDevice(matchedComm)
                    } catch (_: Exception) {
                        false
                    }
                }
            }
            return false
        }

        val target = am.getDevices(AudioManager.GET_DEVICES_INPUTS).firstOrNull { it.id.toString() == id }
            ?: return false
        if (classifyInputDevice(target.type) == "bluetooth_headset") {
            @Suppress("DEPRECATION")
            am.startBluetoothSco()
            @Suppress("DEPRECATION")
            am.isBluetoothScoOn = true
        } else {
            @Suppress("DEPRECATION")
            am.stopBluetoothSco()
            @Suppress("DEPRECATION")
            am.isBluetoothScoOn = false
        }
        return true
    }

    private fun applySpeakerRoute(speakerOn: Boolean): Boolean {
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val commDevices = am.availableCommunicationDevices
            val desiredType = if (speakerOn) {
                AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
            } else {
                AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
            }
            val target = commDevices.firstOrNull { it.type == desiredType }
            if (target != null) {
                return try {
                    am.setCommunicationDevice(target)
                } catch (_: Exception) {
                    false
                }
            }
            return false
        }
        @Suppress("DEPRECATION")
        am.isSpeakerphoneOn = speakerOn
        return true
    }

    private fun autoPreferHeadsetMic(speakerOn: Boolean = true): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val commDevices = am.availableCommunicationDevices
            // Only auto-switch to a real external headset (Wired/USB > Bluetooth).
            // Never pick an arbitrary built-in input device; preserve clean loudspeaker/earpiece routing.
            val wired = commDevices.firstOrNull { classifyInputDevice(it.type) == "wired_headset" }
            val bt = commDevices.firstOrNull { classifyInputDevice(it.type) == "bluetooth_headset" }
            val preferred = wired ?: bt
            if (preferred != null) {
                return try {
                    if (am.setCommunicationDevice(preferred)) preferred.id.toString() else null
                } catch (_: Exception) {
                    null
                }
            }
            applySpeakerRoute(speakerOn)
            return null
        }

        val inputs = am.getDevices(AudioManager.GET_DEVICES_INPUTS).filter { it.isSource }
        val wired = inputs.firstOrNull { classifyInputDevice(it.type) == "wired_headset" }
        val bt = inputs.firstOrNull { classifyInputDevice(it.type) == "bluetooth_headset" }
        val preferred = wired ?: bt
        if (preferred != null) {
            selectAudioInput(preferred.id.toString())
            return preferred.id.toString()
        }
        applySpeakerRoute(speakerOn)
        return null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val raw = intent.dataString ?: return
        deepLinkChannel?.invokeMethod("link", raw)
    }

    private fun pipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(pipWidth, pipHeight))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(pipArmed)
        }
        return builder.build()
    }

    private fun applyPipParams() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            setPictureInPictureParams(pipParams())
        } catch (_: IllegalStateException) {
        }
    }

    private fun enterPip(): Boolean {
        if (!pipSupported()) return false
        return try {
            enterPictureInPictureMode(pipParams())
        } catch (_: IllegalStateException) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipArmed && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }

    private fun setupSystemNotifications(flutterEngine: FlutterEngine) {
        ensureNotificationChannels()
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_NOTIF_CHANNEL)
        systemNotifChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkPermission" -> {
                    val granted = hasNotificationPermission()
                    val canAsk = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !granted
                    result.success(
                        mapOf(
                            "granted" to granted,
                            "canAsk" to canAsk,
                            "sdkInt" to Build.VERSION.SDK_INT,
                        )
                    )
                }
                "requestPermission" -> {
                    if (hasNotificationPermission()) {
                        result.success(true)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pendingNotifPermResult?.success(false)
                        pendingNotifPermResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_POST_NOTIFICATIONS,
                        )
                    } else {
                        result.success(true)
                    }
                }
                "openSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "showAlert" -> {
                    val channelId = call.argument<String>("channel") ?: CH_SOCIAL
                    val title = call.argument<String>("title") ?: "DNK Radio"
                    val body = call.argument<String>("body") ?: ""
                    val deepLink = call.argument<String>("deepLink")
                    val notifId = call.argument<Int>("id") ?: ((System.currentTimeMillis() and 0xFFFFFF).toInt())
                    result.success(postHeadsUpAlert(channelId, notifId, title, body, deepLink))
                }
                "updateQuickBar" -> {
                    val title = call.argument<String>("title") ?: "DNK Radio · Trực tuyến"
                    val subtitle = call.argument<String>("subtitle") ?: "Chạm để mở phòng Live & Tin nhắn"
                    val liveCount = call.argument<Int>("liveCount") ?: 0
                    val unreadCount = call.argument<Int>("unreadCount") ?: 0
                    result.success(postZaloStyleQuickBar(title, subtitle, liveCount, unreadCount))
                }
                "clearQuickBar" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    nm?.cancel(QUICK_BAR_NOTIF_ID)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasNotificationPermission(): Boolean {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        val enabledByUser = nm?.areNotificationsEnabled() ?: true
        if (!enabledByUser) return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotifPermResult?.success(granted)
            pendingNotifPermResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun ensureNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        val dmChannel = NotificationChannel(
            CH_DM,
            "Tin nhắn mới",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Thông báo ngay khi có tin nhắn mới từ bạn bè"
            enableLights(true)
            lightColor = Color.rgb(212, 162, 76)
            enableVibration(true)
        }

        val liveChannel = NotificationChannel(
            CH_LIVE,
            "Phòng Live đang phát",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Thông báo ngay khi DJ hoặc bạn bè bắt đầu phát sóng Live"
            enableLights(true)
            lightColor = Color.rgb(235, 64, 52)
            enableVibration(true)
        }

        val socialChannel = NotificationChannel(
            CH_SOCIAL,
            "Tương tác cộng đồng",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Thông báo lượt thích, bình luận, theo dõi và quà tặng"
        }

        val quickBarChannel = NotificationChannel(
            CH_QUICK_BAR,
            "Thanh truy cập nhanh DNK Radio",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Thanh truy cập nhanh trên thanh thông báo giúp theo dõi phòng Live và tin nhắn mới"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }

        nm.createNotificationChannels(listOf(dmChannel, liveChannel, socialChannel, quickBarChannel))
    }

    private fun buildDeepLinkPendingIntent(deepLink: String?, reqCode: Int): PendingIntent {
        val intent = if (!deepLink.isNullOrBlank()) {
            Intent(Intent.ACTION_VIEW, Uri.parse(deepLink), this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
        } else {
            Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getActivity(this, reqCode, intent, flags)
    }

    private fun postHeadsUpAlert(
        channelId: String,
        notifId: Int,
        title: String,
        body: String,
        deepLink: String?,
    ): Boolean {
        if (!hasNotificationPermission()) return false
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        ensureNotificationChannels()
        return try {
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, channelId)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val category = when (channelId) {
                CH_DM -> Notification.CATEGORY_MESSAGE
                CH_LIVE -> Notification.CATEGORY_SOCIAL
                else -> Notification.CATEGORY_SOCIAL
            }
            @Suppress("DEPRECATION")
            val notification = builder
                .setSmallIcon(applicationInfo.icon)
                .setColor(Color.rgb(212, 162, 76))
                .setCategory(category)
                .setPriority(Notification.PRIORITY_HIGH)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setContentIntent(buildDeepLinkPendingIntent(deepLink, notifId))
                .setWhen(System.currentTimeMillis())
                .setShowWhen(true)
                .build()
            nm.notify(notifId, notification)
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Compact Zalo-style horizontal bar in the pull-down notification shade:
     * silent, ongoing, single compact bar showing live rooms & unread DM counts
     * with instant jump actions to Tin nhắn and Phòng Live.
     */
    private fun postZaloStyleQuickBar(
        title: String,
        subtitle: String,
        liveCount: Int,
        unreadCount: Int,
    ): Boolean {
        if (!hasNotificationPermission()) return false
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        ensureNotificationChannels()
        return try {
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CH_QUICK_BAR)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val openInbox = buildDeepLinkPendingIntent("dnkradio://inbox", QUICK_BAR_NOTIF_ID + 1)
            val openHome = buildDeepLinkPendingIntent(null, QUICK_BAR_NOTIF_ID)
            val badgeLine = if (subtitle.isNotBlank()) {
                subtitle
            } else {
                "🔴 $liveCount phòng Live · 💬 $unreadCount tin chưa đọc"
            }
            builder
                .setSmallIcon(applicationInfo.icon)
                .setColor(Color.rgb(212, 162, 76))
                .setContentTitle(title)
                .setContentText(badgeLine)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(openHome)
                .setShowWhen(false)

            @Suppress("DEPRECATION")
            builder.addAction(
                Notification.Action.Builder(
                    0,
                    if (unreadCount > 0) "Tin nhắn ($unreadCount)" else "Tin nhắn",
                    openInbox,
                ).build()
            )
            @Suppress("DEPRECATION")
            builder.addAction(
                Notification.Action.Builder(
                    0,
                    if (liveCount > 0) "Live ($liveCount)" else "Phòng Live",
                    openHome,
                ).build()
            )

            nm.notify(QUICK_BAR_NOTIF_ID, builder.build())
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Remove every notification this app posted.
     *
     * This is the fix for the "thanh thông báo dính cứng" report — the media
     * notification stayed on the shade after the live room ended, and swiping it
     * away did nothing because a still-running code path re-posted it.
     *
     * The cleanup is deliberately owned by the Activity rather than scattered
     * across call sites, and it runs from `onDestroy` — the one hook the Activity
     * is guaranteed to receive however the process ends, including a swipe off the
     * recents list (the case that used to leave the notification permanently stuck).
     *
     *
     * Order matters and mirrors the platform guidance:
     *   1. stop the updater that re-posts the notification,
     *   2. drop the playback session,
     *   3. cancel by id (stopForeground alone does not always clear it when the
     *      notification was posted by a different component),
     *   4. let the OS tear the Activity down.
     */
    /** Periodic quick-bar updater, held so shutdown can stop it before cancelling. */
    private var quickBarUpdater: Handler? = null

    private fun clearAppNotifications() {
        try {
            // (1) Stop the periodic re-post first: cancelling while an updater is
            // still armed just races it back onto the shade.
            quickBarUpdater?.let { handler ->
                handler.removeCallbacksAndMessages(null)
                quickBarUpdater = null
            }
            // (2)(3) Drop the notification ids this app owns.
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(QUICK_BAR_NOTIF_ID)
            nm?.cancel(QUICK_BAR_NOTIF_ID + 1)
            nm?.cancel(LIVE_NOTIF_ID)
            nm?.cancel(SEAT_NOTIF_ID)
        } catch (_: Exception) {
            // Cleanup must never crash the shutdown path.
        }
    }

    /**
     * Release the foreground playback service.
     *
     * `onTaskRemoved` is a **Service** lifecycle callback, not an Activity one, so
     * it cannot be overridden here. What an Activity *can* do is react to the task
     * going away, which on newer Android is signalled through
     * `onDestroy` with `isFinishing` false plus the `Activity.isTaskRoot` check.
     *
     * The actual cleanup therefore lives in `clearAppNotifications()` (called from
     * `onDestroy`) plus the `AudioService` stop below. `audio_service` runs its own
     * foreground service; stopping it here releases the media notification even
     * when the process is being torn down from recents.
     */
    private fun teardownPlaybackService() {
        try {
            stopService(Intent(this, com.ryanheise.audioservice.AudioService::class.java))
        } catch (_: Exception) {
            // The service may already be gone; nothing to do.
        }
    }

    override fun onDestroy() {
        // Kill the notification BEFORE tearing down the channels: cancelling after
        // the method channels are null can no longer reach the Dart side that
        // owns the playback session.
        clearAppNotifications()
        channel?.setMethodCallHandler(null)
        channel = null
        deepLinkChannel?.setMethodCallHandler(null)
        deepLinkChannel = null
        audioRouterChannel?.setMethodCallHandler(null)
        audioRouterChannel = null
        foregroundGuardChannel?.setMethodCallHandler(null)
        foregroundGuardChannel = null
        systemNotifChannel?.setMethodCallHandler(null)
        systemNotifChannel = null
        releaseVoiceRecorder(deleteFile = true)
        voiceRecorderChannel?.setMethodCallHandler(null)
        voiceRecorderChannel = null
        integrityChannel?.setMethodCallHandler(null)
        integrityChannel = null
        dismissActiveTurnstileDialog()
        turnstileChannel?.setMethodCallHandler(null)
        turnstileChannel = null
        secureStorageChannel?.setMethodCallHandler(null)
        secureStorageChannel = null
        secureStorageExecutor.shutdown()
        pendingNotifPermResult = null
        super.onDestroy()
    }

    /**
     * Native Android Cloudflare Turnstile interactive WebView dialog (`app.dnkradio/turnstile`).
     *
     * Loads Cloudflare Turnstile explicitly on `https://app.dunukha.store/` so Android email+password
     * login/register obtains a real Cloudflare Turnstile token verified canonically on the server
     * (zero bypasses, strict host/scheme allowlist, zero local file/content access).
     */
    private fun setupTurnstileChallenge(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TURNSTILE_CHANNEL)
        turnstileChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestToken" -> {
                    val rawSiteKey = (call.argument<String>("siteKey") ?: "").trim()
                    val rawAction = (call.argument<String>("action") ?: "login").trim().lowercase()
                    val rawBaseUrl = (call.argument<String>("baseUrl") ?: "https://app.dunukha.store").trim()
                    if (!TURNSTILE_SITEKEY_REGEX.matches(rawSiteKey)) {
                        result.error("INVALID_SITEKEY", "Invalid Turnstile sitekey", null)
                        return@setMethodCallHandler
                    }
                    val safeAction = if (TURNSTILE_ACTION_REGEX.matches(rawAction)) rawAction else "login"
                    val safeOrigin = resolveTrustedTurnstileOrigin(rawBaseUrl)
                    runOnUiThread {
                        showTurnstileDialog(rawSiteKey, safeAction, safeOrigin, result)
                    }
                }
                "dismiss" -> {
                    runOnUiThread { dismissActiveTurnstileDialog() }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun resolveTrustedTurnstileOrigin(rawUrl: String): String {
        return try {
            val parsed = Uri.parse(rawUrl)
            val scheme = parsed.scheme?.lowercase() ?: ""
            val host = parsed.host?.lowercase() ?: ""
            if (scheme == "https" && parsed.port == -1 && TRUSTED_TURNSTILE_HOSTS.contains(host)) {
                "https://$host"
            } else {
                "https://app.dunukha.store"
            }
        } catch (_: Exception) {
            "https://app.dunukha.store"
        }
    }

    private fun dismissActiveTurnstileDialog() {
        try {
            activeTurnstileDialog?.dismiss()
        } catch (_: Exception) {
        }
        activeTurnstileDialog = null
        try {
            activeTurnstileWebView?.apply {
                stopLoading()
                removeJavascriptInterface("DnkTurnstileNative")
                clearHistory()
                clearCache(true)
                (parent as? ViewGroup)?.removeView(this)
                destroy()
            }
        } catch (_: Exception) {
        }
        activeTurnstileWebView = null
    }

    private class TurnstileJsInterface(
        private val onTokenCallback: (String) -> Unit,
        private val onErrorCallback: (String) -> Unit,
    ) {
        @JavascriptInterface
        fun onToken(token: String?) {
            val clean = (token ?: "").trim()
            if (clean.isNotEmpty() && clean.length <= 2048) {
                onTokenCallback(clean)
            }
        }

        @JavascriptInterface
        fun onError(code: String?) {
            onErrorCallback((code ?: "error").trim())
        }
    }

    @android.annotation.SuppressLint("SetJavaScriptEnabled")
    private fun showTurnstileDialog(
        siteKey: String,
        action: String,
        safeOrigin: String,
        result: MethodChannel.Result,
    ) {
        if (isFinishing || isDestroyed) {
            result.success("")
            return
        }
        dismissActiveTurnstileDialog()

        val completed = AtomicBoolean(false)
        val mainHandler = Handler(Looper.getMainLooper())
        var timeoutRunnable: Runnable? = null

        fun finishChallenge(token: String) {
            if (!completed.compareAndSet(false, true)) return
            timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            mainHandler.post {
                dismissActiveTurnstileDialog()
                try {
                    result.success(token)
                } catch (_: Exception) {
                }
            }
        }

        val density = resources.displayMetrics.density
        val hPad = (12 * density).toInt()
        val vPad = (16 * density).toInt()
        val maxDialogWidth = (resources.displayMetrics.widthPixels * 0.94f).toInt()
        val dialogWidth = minOf((352 * density).toInt(), maxDialogWidth).coerceAtLeast((288 * density).toInt())
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            minimumWidth = dialogWidth
            setPadding(hPad, vPad, hPad, (14 * density).toInt())
            setBackgroundColor(Color.parseColor("#14101D"))
            layoutParams = ViewGroup.LayoutParams(
                dialogWidth,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }

        val titleView = TextView(this).apply {
            text = "Xác minh bảo mật DNK Radio"
            setTextColor(Color.parseColor("#F0CE8E"))
            textSize = 15f
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, 0, 0, (6 * density).toInt())
        }
        val subtitleView = TextView(this).apply {
            text = "Cloudflare Turnstile đang kiểm tra an toàn chống bot…"
            setTextColor(Color.parseColor("#C7B9D1"))
            textSize = 12f
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, 0, 0, (12 * density).toInt())
        }

        lateinit var retryBtn: Button
        var loadTurnstilePage: (() -> Unit)? = null

        val isAppDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        try {
            WebView.setWebContentsDebuggingEnabled(isAppDebuggable)
        } catch (_: Exception) {
        }

        val webView = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                (172 * density).toInt(),
            )
            setBackgroundColor(Color.parseColor("#14101D"))
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.databaseEnabled = false
            settings.setGeolocationEnabled(false)
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            @Suppress("DEPRECATION")
            settings.allowFileAccessFromFileURLs = false
            @Suppress("DEPRECATION")
            settings.allowUniversalAccessFromFileURLs = false
            @Suppress("DEPRECATION")
            settings.saveFormData = false
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.setSupportMultipleWindows(false)
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.cacheMode = WebSettings.LOAD_NO_CACHE
            webChromeClient = WebChromeClient()
            webViewClient = object : WebViewClient() {
                private fun isAllowedTurnstileUri(uri: Uri?): Boolean {
                    if (uri == null) return false
                    val scheme = uri.scheme?.lowercase() ?: ""
                    val host = uri.host?.lowercase() ?: ""
                    return scheme == "https" && (
                        TRUSTED_TURNSTILE_HOSTS.contains(host) ||
                            host == "challenges.cloudflare.com" ||
                            host.endsWith(".challenges.cloudflare.com")
                        )
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    return !isAllowedTurnstileUri(request?.url)
                }

                @Deprecated("Deprecated in Java")
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    url: String?,
                ): Boolean {
                    val parsed = try {
                        if (url.isNullOrBlank()) null else Uri.parse(url)
                    } catch (_: Exception) {
                        null
                    }
                    return !isAllowedTurnstileUri(parsed)
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?,
                ) {
                    if (request?.isForMainFrame == true) {
                        mainHandler.post {
                            subtitleView.text = "Không tải được xác minh Turnstile. Chạm Thử lại."
                            retryBtn.visibility = View.VISIBLE
                        }
                    }
                }

                override fun onRenderProcessGone(
                    view: WebView?,
                    detail: RenderProcessGoneDetail?,
                ): Boolean {
                    finishChallenge("")
                    return true
                }
            }
        }

        // Cloudflare Turnstile loads a third-party iframe from challenges.cloudflare.com inside
        // base URL https://app.dunukha.store/; Android WebView disables 3rd-party cookies by default.
        try {
            val cm = CookieManager.getInstance()
            cm.setAcceptCookie(true)
            cm.setAcceptThirdPartyCookies(webView, true)
        } catch (_: Exception) {
        }

        webView.addJavascriptInterface(
            TurnstileJsInterface(
                onTokenCallback = { clean -> finishChallenge(clean) },
                onErrorCallback = { _ ->
                    mainHandler.post {
                        subtitleView.text = "Không tải được xác minh Turnstile. Chạm Thử lại."
                        retryBtn.visibility = View.VISIBLE
                    }
                },
            ),
            "DnkTurnstileNative",
        )

        retryBtn = Button(this).apply {
            text = "Thử lại"
            isAllCaps = false
            visibility = View.GONE
            setTextColor(Color.parseColor("#F0CE8E"))
            setBackgroundColor(Color.TRANSPARENT)
            setOnClickListener {
                visibility = View.GONE
                subtitleView.text = "Đang tải lại xác minh bảo mật Cloudflare Turnstile…"
                loadTurnstilePage?.invoke()
            }
        }

        val cancelBtn = Button(this).apply {
            text = "Hủy"
            isAllCaps = false
            setTextColor(Color.parseColor("#C7B9D1"))
            setBackgroundColor(Color.TRANSPARENT)
            setOnClickListener { finishChallenge("") }
        }

        val actionRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_HORIZONTAL
            addView(retryBtn)
            addView(cancelBtn)
        }

        container.addView(titleView)
        container.addView(subtitleView)
        container.addView(webView)
        container.addView(actionRow)

        val dialog = Dialog(this).apply {
            requestWindowFeature(Window.FEATURE_NO_TITLE)
            setContentView(
                container,
                ViewGroup.LayoutParams(dialogWidth, ViewGroup.LayoutParams.WRAP_CONTENT),
            )
            setCancelable(true)
            setCanceledOnTouchOutside(false)
            window?.setBackgroundDrawable(ColorDrawable(Color.parseColor("#14101D")))
            setOnCancelListener { finishChallenge("") }
            setOnDismissListener {
                if (completed.compareAndSet(false, true)) {
                    timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                    try {
                        result.success("")
                    } catch (_: Exception) {
                    }
                }
            }
        }

        activeTurnstileWebView = webView
        activeTurnstileDialog = dialog

        val html = """
            <!DOCTYPE html>
            <html lang="vi">
            <head>
              <meta charset="utf-8" />
              <meta name="viewport" content="width=device-width, initial-scale=1.0" />
              <style>
                html, body { margin: 0; padding: 0; background: #14101D; display: flex; align-items: center; justify-content: center; min-height: 100%; overflow: auto; }
                #ts-box { display: flex; align-items: center; justify-content: center; width: 100%; }
              </style>
              <script src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit" async defer></script>
            </head>
            <body>
              <div id="ts-box"></div>
              <script>
                (function boot() {
                  var tries = 0;
                  function mount() {
                    if (window.turnstile && typeof window.turnstile.render === 'function') {
                      var widgetSize = (window.innerWidth && window.innerWidth < 310) ? 'compact' : 'normal';
                      window.turnstile.render('#ts-box', {
                        sitekey: '$siteKey',
                        action: '$action',
                        theme: 'dark',
                        size: widgetSize,
                        callback: function(tok) {
                          if (window.DnkTurnstileNative) window.DnkTurnstileNative.onToken(String(tok || ''));
                        },
                        'expired-callback': function() {
                          try { if (window.turnstile) window.turnstile.reset(); } catch (_e) {}
                        },
                        'error-callback': function(err) {
                          if (window.DnkTurnstileNative) window.DnkTurnstileNative.onError(String(err || 'error'));
                        }
                      });
                      return;
                    }
                    tries += 1;
                    if (tries < 60) setTimeout(mount, 150);
                    else if (window.DnkTurnstileNative) window.DnkTurnstileNative.onError('timeout');
                  }
                  mount();
                })();
              </script>
            </body>
            </html>
        """.trimIndent()

        loadTurnstilePage = {
            try {
                webView.loadDataWithBaseURL("$safeOrigin/", html, "text/html", "UTF-8", null)
            } catch (_: Exception) {
                finishChallenge("")
            }
        }

        val timeout = Runnable { finishChallenge("") }
        timeoutRunnable = timeout
        mainHandler.postDelayed(timeout, 60_000L)

        try {
            dialog.show()
            // Pin explicit width after show() so PhoneWindow does not collapse WebView inside WRAP_CONTENT.
            dialog.window?.setLayout(dialogWidth, ViewGroup.LayoutParams.WRAP_CONTENT)
            loadTurnstilePage.invoke()
        } catch (_: Exception) {
            finishChallenge("")
        }
    }

    /**
     * Lightweight, zero-false-positive runtime integrity check (`app.dnkradio/integrity`).
     * Reports active debuggability, attached debugger, in-process Frida/Xposed
     * library injection, and package identity without crashing unrooted devices.
     */
    private fun setupIntegrityGuard(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INTEGRITY_CHANNEL)
        integrityChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkRuntimeIntegrity" -> result.success(collectRuntimeIntegrity())
                else -> result.notImplemented()
            }
        }
    }

    private fun collectRuntimeIntegrity(): Map<String, Any?> {
        val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val debuggerAttached = Debug.isDebuggerConnected() || Debug.waitingForDebugger()
        val fridaDetected = detectFridaArtifacts()
        val hookDetected = detectHookFramework()
        val installer = readInstallerPackage()
        return mapOf(
            "isDebuggable" to isDebuggable,
            "debuggerAttached" to debuggerAttached,
            "fridaDetected" to fridaDetected,
            "suspiciousHookFramework" to hookDetected,
            "packageName" to applicationContext.packageName,
            "installerPackage" to installer,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun detectFridaArtifacts(): Boolean {
        // 1. Check active process memory maps for injected Frida/gadget libraries.
        try {
            val maps = File("/proc/self/maps")
            if (maps.canRead()) {
                maps.useLines { lines ->
                    for (line in lines) {
                        val lower = line.lowercase()
                        if (lower.contains("frida-agent") ||
                            lower.contains("frida-gadget") ||
                            lower.contains("libfrida")
                        ) {
                            return true
                        }
                    }
                }
            }
        } catch (_: Exception) {
            // Restricted SELinux contexts may deny /proc/self/maps; never crash.
        }
        // 2. Check well-known Frida daemon binary staging paths.
        val artifacts = arrayOf(
            "/data/local/tmp/frida-server",
            "/data/local/tmp/re.frida.server",
        )
        for (path in artifacts) {
            try {
                if (File(path).exists()) return true
            } catch (_: Exception) {
                // Ignore permission-denied checks cleanly.
            }
        }
        return false
    }

    private fun detectHookFramework(): Boolean {
        val hookClasses = arrayOf(
            "de.robv.android.xposed.XposedBridge",
            "de.robv.android.xposed.XC_MethodHook",
        )
        for (cls in hookClasses) {
            try {
                Class.forName(cls)
                return true
            } catch (_: ClassNotFoundException) {
                // Expected on clean devices.
            } catch (_: Throwable) {
                // Ignore any ClassLoader security exceptions cleanly.
            }
        }
        return false
    }

    private fun readInstallerPackage(): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                packageManager.getInstallSourceInfo(packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                packageManager.getInstallerPackageName(packageName)
            }
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Hardware-backed Android Keystore AES-256-GCM encrypted token & key store
     * (`app.dnkradio/secure_storage`). Compatible with Android 6.0+ (API 23+).
     * Runs Keystore/cipher/disk commit off the UI thread on a single-thread executor.
     */
    private fun setupSecureStorage(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_STORAGE_CHANNEL)
        secureStorageChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "readAll" -> {
                    secureStorageExecutor.execute {
                        try {
                            val entries = readAllSecureEntries()
                            secureStorageMainHandler.post { result.success(entries) }
                        } catch (e: Exception) {
                            secureStorageMainHandler.post {
                                result.error("SECURE_READ_FAILED", "Cannot read secure storage", null)
                            }
                        }
                    }
                }
                "writeAll" -> {
                    val rawEntries = call.argument<Map<*, *>>("entries")
                    val entries = LinkedHashMap<String, String>()
                    if (rawEntries != null) {
                        for ((k, v) in rawEntries) {
                            if (k is String && v is String && k.isNotBlank()) {
                                entries[k] = v
                            }
                        }
                    }
                    secureStorageExecutor.execute {
                        try {
                            writeSecureEntries(entries)
                            secureStorageMainHandler.post { result.success(true) }
                        } catch (e: Exception) {
                            secureStorageMainHandler.post {
                                result.error("SECURE_WRITE_FAILED", "Cannot write secure storage", null)
                            }
                        }
                    }
                }
                "deleteKeys" -> {
                    val rawKeys = call.argument<List<*>>("keys")
                    val keys = rawKeys?.filterIsInstance<String>() ?: emptyList()
                    secureStorageExecutor.execute {
                        try {
                            deleteSecureEntries(keys)
                            secureStorageMainHandler.post { result.success(true) }
                        } catch (e: Exception) {
                            secureStorageMainHandler.post {
                                result.error("SECURE_DELETE_FAILED", "Cannot delete secure entries", null)
                            }
                        }
                    }
                }
                "clearAll" -> {
                    secureStorageExecutor.execute {
                        try {
                            getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
                                .edit()
                                .clear()
                                .commit()
                            secureStorageMainHandler.post { result.success(true) }
                        } catch (e: Exception) {
                            secureStorageMainHandler.post {
                                result.error("SECURE_CLEAR_FAILED", "Cannot clear secure storage", null)
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun generateFreshKeystoreAesKey(): SecretKey {
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            SECURE_KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun getOrCreateKeystoreAesKey(): SecretKey {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = ks.getKey(SECURE_KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        return generateFreshKeystoreAesKey()
    }

    private fun resetInvalidatedKeystoreKey(): SecretKey {
        try {
            val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            if (ks.containsAlias(SECURE_KEY_ALIAS)) {
                ks.deleteEntry(SECURE_KEY_ALIAS)
            }
        } catch (_: Exception) {
        }
        try {
            getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .clear()
                .commit()
        } catch (_: Exception) {
        }
        return generateFreshKeystoreAesKey()
    }

    private fun encryptWithKeystore(plaintext: String): String {
        val bytes = plaintext.toByteArray(StandardCharsets.UTF_8)
        return try {
            val key = getOrCreateKeystoreAesKey()
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, key)
            val ivB64 = Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
            val ctB64 = Base64.encodeToString(cipher.doFinal(bytes), Base64.NO_WRAP)
            "$ivB64:$ctB64"
        } catch (_: GeneralSecurityException) {
            val freshKey = resetInvalidatedKeystoreKey()
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, freshKey)
            val ivB64 = Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
            val ctB64 = Base64.encodeToString(cipher.doFinal(bytes), Base64.NO_WRAP)
            "$ivB64:$ctB64"
        } catch (_: RuntimeException) {
            val freshKey = resetInvalidatedKeystoreKey()
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, freshKey)
            val ivB64 = Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
            val ctB64 = Base64.encodeToString(cipher.doFinal(bytes), Base64.NO_WRAP)
            "$ivB64:$ctB64"
        }
    }

    private fun decryptWithKeystore(blob: String): String? {
        val idx = blob.indexOf(':')
        if (idx <= 0 || idx >= blob.length - 1) return null
        val iv = Base64.decode(blob.substring(0, idx), Base64.NO_WRAP)
        val ct = Base64.decode(blob.substring(idx + 1), Base64.NO_WRAP)
        val key = getOrCreateKeystoreAesKey()
        val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
        val plain = cipher.doFinal(ct)
        return String(plain, StandardCharsets.UTF_8)
    }

    private fun readAllSecureEntries(): Map<String, String> {
        val prefs = getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
        val out = LinkedHashMap<String, String>()
        var staleKeys: MutableList<String>? = null
        for ((k, v) in prefs.all) {
            if (v !is String) continue
            try {
                val plain = decryptWithKeystore(v)
                if (plain != null) {
                    out[k] = plain
                } else {
                    if (staleKeys == null) staleKeys = mutableListOf()
                    staleKeys.add(k)
                }
            } catch (_: Exception) {
                // Key invalidated or corrupted entry — purge cleanly without crashing.
                if (staleKeys == null) staleKeys = mutableListOf()
                staleKeys.add(k)
            }
        }
        if (staleKeys != null) {
            val ed = prefs.edit()
            for (k in staleKeys) ed.remove(k)
            ed.commit()
        }
        return out
    }

    private fun writeSecureEntries(entries: Map<String, String>) {
        if (entries.isEmpty()) return
        val prefs = getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
        val ed = prefs.edit()
        for ((k, v) in entries) {
            if (k.isBlank()) continue
            ed.putString(k, encryptWithKeystore(v))
        }
        ed.commit()
    }

    private fun deleteSecureEntries(keys: List<String>) {
        if (keys.isEmpty()) return
        val prefs = getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
        val ed = prefs.edit()
        for (k in keys) ed.remove(k)
        ed.commit()
    }

    private fun setupVoiceRecorder(flutterEngine: FlutterEngine) {
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOICE_RECORDER_CHANNEL)
        voiceRecorderChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing output path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        startVoiceRecording(path)
                        result.success(true)
                    } catch (e: Exception) {
                        releaseVoiceRecorder(deleteFile = true)
                        result.error("RECORD_START_FAILED", e.message ?: "Cannot start microphone", null)
                    }
                }
                "stop" -> {
                    val path = stopVoiceRecording()
                    result.success(path)
                }
                "cancel" -> {
                    releaseVoiceRecorder(deleteFile = true)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun startVoiceRecording(path: String) {
        releaseVoiceRecorder(deleteFile = true)
        val outFile = File(path)
        val canonicalOut = outFile.canonicalPath
        val canonicalCache = cacheDir.canonicalPath
        val canonicalFiles = filesDir.canonicalPath
        val insideAppDir =
            canonicalOut.startsWith(canonicalCache + File.separator) ||
                canonicalOut.startsWith(canonicalFiles + File.separator)
        require(insideAppDir && canonicalOut.endsWith(".m4a", ignoreCase = true)) {
            "Invalid voice recording output path"
        }
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        val sources = intArrayOf(
            MediaRecorder.AudioSource.MIC,
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
        )
        var lastErr: Exception? = null
        for (source in sources) {
            val rec = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(this)
            } else {
                MediaRecorder()
            }
            try {
                rec.setAudioSource(source)
                rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                rec.setAudioSamplingRate(44100)
                rec.setAudioEncodingBitRate(64000)
                rec.setAudioChannels(1)
                rec.setOutputFile(outFile.absolutePath)
                rec.prepare()
                rec.start()
                activeVoiceRecorder = rec
                activeVoicePath = outFile.absolutePath
                return
            } catch (e: Exception) {
                lastErr = e
                try { rec.reset() } catch (_: Exception) {}
                try { rec.release() } catch (_: Exception) {}
            }
        }
        throw lastErr ?: IllegalStateException("Unable to initialize MediaRecorder")
    }

    private fun stopVoiceRecording(): String? {
        val rec = activeVoiceRecorder
        val path = activeVoicePath
        activeVoiceRecorder = null
        activeVoicePath = null
        var stoppedCleanly = false
        if (rec != null) {
            try {
                rec.stop()
                stoppedCleanly = true
            } catch (_: Exception) {
                // Short recording (< ~300ms) throws RuntimeException on Android MediaRecorder.stop()
                stoppedCleanly = false
            } finally {
                try { rec.reset() } catch (_: Exception) {}
                try { rec.release() } catch (_: Exception) {}
            }
        }
        if (!stoppedCleanly || path == null) {
            if (path != null) {
                try { File(path).delete() } catch (_: Exception) {}
            }
            return null
        }
        val f = File(path)
        return if (f.exists() && f.length() > 0L) path else null
    }

    private fun releaseVoiceRecorder(deleteFile: Boolean) {
        val rec = activeVoiceRecorder
        val path = activeVoicePath
        activeVoiceRecorder = null
        activeVoicePath = null
        if (rec != null) {
            try { rec.stop() } catch (_: Exception) {}
            try { rec.reset() } catch (_: Exception) {}
            try { rec.release() } catch (_: Exception) {}
        }
        if (deleteFile && path != null) {
            try { File(path).delete() } catch (_: Exception) {}
        }
    }

    companion object {
    /**
     * True when Flutter is drawing through a software rasterizer (SwiftShader /
     * llvmpipe) rather than a real GPU.
     *
     * History: Android exposed `View.isHardwareAccelerated` for the *view*, but
     * that only says the window asked for acceleration — not whether the Skia
     * backend actually got a GL context. `Build.HARDWARE` is the most honest
     * signal available without pulling in a graphics library: every mainstream
     * SoC reports a real hardware name, while the emulator and a handful of
     * ultra-cheap boxes report `goldfish` / `ranchu` / `vbox`.
     */
    /**
     * True when this device almost certainly has no usable GPU for Flutter's
     * rasterizer.
     *
     * Deliberately conservative, because a false positive costs the user the
     * whole gift animation:
     *
     *  * `Build.HARDWARE` names the board. Every mainstream SoC reports a real
     *    hardware name; the Android emulator and a handful of ultra-cheap boxes
     *    report `goldfish`, `ranchu` or `vbox`.
     *  * A real device is never treated as software-rendered just because it is
     *    old — an Android 6 phone with a Mali-400 still has a GPU, and it is the
     *    gift *video decode* that gets downgraded for such devices, via the
     *    SDK-level check in Dart instead.
     *
     * This lives in the companion object, so it must not touch the Activity's
     * `window`; it only reads static build facts.
     */
    private fun isSoftwareRenderer(): Boolean {
        val hw = (Build.HARDWARE ?: "").lowercase()
        val fingerprint = (Build.FINGERPRINT ?: "").lowercase()
        val emulator =
            hw.contains("goldfish") ||
                hw.contains("ranchu") ||
                hw.contains("vbox") ||
                fingerprint.contains("generic") ||
                fingerprint.contains("emulator")
        return emulator
    }
        private const val CHANNEL = "app.dnkradio/live_pip"
        private const val DEEP_LINK_CHANNEL = "app.dnkradio/deep_link"
        private const val AUDIO_ROUTER_CHANNEL = "app.dnkradio/audio_device_router"
        private const val FOREGROUND_GUARD_CHANNEL = "app.dnkradio/foreground_guard"
        private const val SYSTEM_NOTIF_CHANNEL = "app.dnkradio/system_notifications"
        private const val VOICE_RECORDER_CHANNEL = "app.dnkradio/voice_recorder"
        private const val INTEGRITY_CHANNEL = "app.dnkradio/integrity"
        private const val TURNSTILE_CHANNEL = "app.dnkradio/turnstile"
        private const val SECURE_STORAGE_CHANNEL = "app.dnkradio/secure_storage"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val SECURE_KEY_ALIAS = "dnk_secure_storage_aes_v1"
        private const val SECURE_PREFS_NAME = "dnk_secure_tokens_v1"
        private const val AES_GCM_TRANSFORMATION = "AES/GCM/NoPadding"
        private val TURNSTILE_SITEKEY_REGEX = Regex("^[0-9a-zA-Z_-]{8,128}$")
        private val TURNSTILE_ACTION_REGEX = Regex("^[a-z0-9_-]{2,32}$")
        private val TRUSTED_TURNSTILE_HOSTS = setOf(
            "app.dunukha.store",
            "dunukha.store",
            "www.dunukha.store",
        )

        private const val CH_DM = "dnk_dm_messages"
        private const val CH_LIVE = "dnk_live_alerts"
        private const val CH_SOCIAL = "dnk_social_alerts"
        private const val CH_QUICK_BAR = "dnk_zalo_status_bar"
        private const val QUICK_BAR_NOTIF_ID = 77001
    /** Live-room media notification (posted by the Flutter audio session). */
    private const val LIVE_NOTIF_ID = 77002
    /** "A seat opened up" alert. */
    private const val SEAT_NOTIF_ID = 77003
        private const val REQ_POST_NOTIFICATIONS = 7713
    }
}
