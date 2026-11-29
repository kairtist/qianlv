package cn.yokawa.biyin

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.widget.Toast
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 导出音频到用户自选的文件夹。
 *
 * 用 SAF（ACTION_OPEN_DOCUMENT_TREE）拿目录授权，再用 DocumentsContract
 * 往里面写文件——不需要任何存储权限，Android 8 到 16 都能用。
 */
class MainActivity : AudioServiceActivity() {

    private val channelName = "cn.yokawa.biyin/export"
    private val requestTree = 41201
    private var pendingResult: MethodChannel.Result? = null

    private val systemChannelName = "cn.yokawa.biyin/system"
    private val requestNotify = 41301
    private var notifyResult: MethodChannel.Result? = null

    private val requestStorage = 41401
    private var qrBytes: ByteArray? = null
    private var qrName: String? = null
    private var qrResult: MethodChannel.Result? = null

    companion object {
        /// 渠道 ID 必须和 Dart 侧 AudioService.init 里传的一致。
        /// 带版本号是因为渠道的重要性一旦创建就改不了，换 ID 等于重新来过。
        /// v4：荣耀 / HarmonyOS 把 LOW 重要性的通知当「静默通知」处理，
        /// 折叠掉 MediaStyle 的按钮，也不进控制中心的媒体卡片。
        /// 改成 DEFAULT + 关闭声音震动，既保留按钮，又不会切歌「叮」一下。
        const val CHANNEL_ID = "cn.yokawa.biyin.channel.audio.v4"

        /// 界面是不是在前台。下载完成时据此决定「直接弹安装器」还是「发通知」。
        var isForeground = false

        /// 通往 Dart 的通道，给 UpdateService 传话用
        private var dartChannel: MethodChannel? = null

        /// 启动 Activity 时带过来的意图，Dart 起来后会来取一次
        private var pendingAction: String? = null
        private var pendingApkPath: String? = null

        fun sendToDart(method: String) {
            try {
                dartChannel?.invokeMethod(method, null)
            } catch (_: Exception) {
            }
        }

        /**
         * 调起系统安装器。返回 null 表示已经拉起，返回字符串是给用户看的原因。
         *
         * 抽成静态是因为 UpdateService 也要用：下载完的时候服务还在，
         * Activity 可能已经不在前台了。
         */
        fun launchInstaller(context: Context, path: String): String? {
            val file = File(path)
            if (!file.exists() || file.length() <= 0L) {
                return "安装包不存在，重新下载一次试试"
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !context.packageManager.canRequestPackageInstalls()
            ) {
                return "请在系统设置里允许千律安装应用"
            }
            return try {
                val uri = FileProvider.getUriForFile(
                    context,
                    "${context.packageName}.fileprovider",
                    file,
                )
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                null
            } catch (e: Exception) {
                e.message ?: "调起安装器失败"
            }
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // 抢在 AudioService 之前把渠道建好并锁定属性。
        // 之后它用同一个 ID 再建一次，系统只会更新名称，不会覆盖重要性。
        ensureChannel()
        UpdateService.ensureChannels(this)
        handleIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
        // 点「下载完成」那条通知进来时，onCreate 阶段还不算前台，
        // 装不了，先存着，等这里再补上
        val apk = pendingApkPath
        if (!apk.isNullOrBlank()) {
            pendingApkPath = null
            launchInstaller(this, apk)
        }
    }

    override fun onPause() {
        isForeground = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    /// 通知栏点过来时带了什么活，先记下来，能直接给 Dart 就直接给。
    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.getBooleanExtra("openUpdatePanel", false)) {
            intent.removeExtra("openUpdatePanel")
            pendingAction = "openUpdatePanel"
            sendToDart("openUpdatePanel")
        }
        val apk = intent.getStringExtra("installApkPath")
        if (!apk.isNullOrBlank()) {
            intent.removeExtra("installApkPath")
            if (isForeground) {
                launchInstaller(this, apk)
            } else {
                pendingApkPath = apk
            }
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "播放控制",
            // DEFAULT 而不是 LOW：部分国产 ROM 会把 LOW 判成静默通知，
            // 静默通知不展开操作按钮、也不进媒体卡片。声音和震动在下面关掉，
            // 所以听感上和 LOW 一样安静。
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "在通知栏和锁屏上显示正在播放的音频"
            setShowBadge(false)
            // 双保险：有些 ROM 对 DEFAULT 会补一个默认提示音，显式置空
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
        // 老的 v3 渠道不再使用，留着只会在设置页里多出一条重复的「播放控制」。
        // 大概率还能顺带清掉用户之前手动关掉的开关。
        for (old in listOf("cn.yokawa.biyin.channel.audio.v3", "cn.yokawa.biyin.channel.audio.v2")) {
            runCatching { manager.deleteNotificationChannel(old) }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFolder" -> pickFolder(result)
                    "copyFile" -> {
                        val tree = call.argument<String>("treeUri")
                        val path = call.argument<String>("path")
                        val name = call.argument<String>("name")
                        if (tree == null || path == null || name == null) {
                            result.error("bad_args", "参数不完整", null)
                        } else {
                            try {
                                result.success(copyFile(tree, path, name))
                            } catch (e: Exception) {
                                result.error("copy_failed", e.message, null)
                            }
                        }
                    }
                    "exportMp3" -> {
                        val tree = call.argument<String>("treeUri")
                        val path = call.argument<String>("path")
                        val name = call.argument<String>("name")
                        if (tree == null || path == null || name == null) {
                            result.error("bad_args", "参数不完整", null)
                            return@setMethodCallHandler
                        }
                        val title = call.argument<String>("title") ?: ""
                        val artist = call.argument<String>("artist") ?: ""
                        val cover = call.argument<String>("coverPath")
                        // 转一首歌要几秒，放主线程会直接 ANR
                        Thread {
                            try {
                                val uri = exportMp3(tree, path, name, title, artist, cover)
                                runOnUiThread { result.success(uri) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("mp3_failed", e.message ?: "转码失败", null)
                                }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }

        // Android 13 起通知要运行时授权，没给的话前台服务的通知会被系统直接丢掉，
        // 表现就是「播着歌但通知栏什么都没有」
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "notificationStatus" -> result.success(notificationStatus())
                    "requestNotification" -> requestNotification(result)
                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "testNotification" -> {
                        sendTestNotification()
                        result.success(null)
                    }
                    // 临时诊断：把播放通知的真实状态倒出来。
                    // 「有封面没按钮、控制中心不认」这种问题靠猜定位不了，
                    // 直接读 activeNotifications，看 actions 到底有几个、
                    // 是不是 MediaStyle、服务在不在前台。
                    "diagNotifications" -> result.success(diagNotifications())
                    "testPlainNotification" -> {
                        sendPlainTest()
                        result.success(null)
                    }
                    // 应用内更新下载完 apk 后，交给系统安装器。
                    // 注意：这里只负责「调起」，安装确认框永远由系统弹出，
                    // 用户点取消就什么都没发生，不存在静默安装。
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("bad_args", "路径为空", null)
                        } else {
                            installApk(path, result)
                        }
                    }
                    // 备用出口：关于页里的仓库地址用它跳浏览器
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("bad_args", "链接为空", null)
                        } else {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("no_browser", e.message, null)
                            }
                        }
                    }
                    // 扫码登录页的「存二维码并打开 B 站」：
                    // 二维码先落进相册，再拉起客户端，让用户在扫一扫里从相册挑。
                    "saveQr" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name") ?: "qianlv_qr.png"
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("bad_args", "图片是空的", null)
                        } else {
                            saveQr(bytes, name, result)
                        }
                    }
                    "openBili" -> result.success(openBili())
                    else -> result.notImplemented()
                }
            }

        // 更新下载：进度通知、取消、点通知回到面板。
        // 下载本体在 Dart 侧跑，这里只负责通知和前后台判断。
        val updateChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.yokawa.biyin/update",
        )
        dartChannel = updateChannel
        updateChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startUpdate" -> {
                    val name = call.argument<String>("fileName") ?: "新版本"
                    val total = call.argument<Int>("total") ?: 0
                    UpdateService.start(this, name, total)
                    result.success(null)
                }
                "updateProgress" -> {
                    val received = call.argument<Int>("received") ?: 0
                    val total = call.argument<Int>("total") ?: 0
                    UpdateService.progress(this, received, total)
                    result.success(null)
                }
                "finishUpdate" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("bad_args", "路径为空", null)
                    } else {
                        UpdateService.done(this, path, File(path).name)
                        result.success(null)
                    }
                }
                "stopUpdate" -> {
                    UpdateService.cancelForeground(this)
                    result.success(null)
                }
                "consumePendingAction" -> {
                    val action = pendingAction
                    pendingAction = null
                    result.success(action)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * 调起系统安装器。
     *
     * Android 8 起需要用户在系统里单独允许「安装未知应用」，没给就跳过去让他开，
     * 开了回来再点一次。Android 7 起传 file:// 会直接崩，必须走 FileProvider。
     */
    private fun installApk(path: String, result: MethodChannel.Result) {
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) {
            result.error("missing_apk", "安装包不存在，重新下载一次试试", null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName"),
                    ),
                )
                result.error("need_permission", "请在设置里允许千律安装应用，然后回来再点一次", null)
            } catch (e: Exception) {
                result.error("no_settings", "打不开安装权限设置页", null)
            }
            return
        }

        try {
            val err = launchInstaller(this, path)
            if (err == null) {
                result.success(null)
            } else {
                result.error("install_failed", err, null)
            }
        } catch (e: Exception) {
            result.error("install_failed", e.message ?: "调起安装器失败", null)
        }
    }

    /**
     * 把二维码写进系统相册。
     *
     * Android 10 起往 MediaStore 塞自己的图不需要任何权限；
     * 9 以下还得先要一个写外部存储，所以顺手处理一下。
     */
    private fun saveQr(bytes: ByteArray, name: String, result: MethodChannel.Result) {
        val needPermission = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        if (needPermission) {
            if (qrResult != null) {
                result.error("busy", "上一次保存还没结束", null)
                return
            }
            qrBytes = bytes
            qrName = name
            qrResult = result
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                requestStorage,
            )
            return
        }
        try {
            result.success(writeQr(bytes, name))
        } catch (e: Exception) {
            result.error("save_failed", e.message ?: "存进相册失败", null)
        }
    }

    private fun writeQr(bytes: ByteArray, name: String): String {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // 单独开个文件夹，登录码攒多了好一次性清掉
                put(
                    MediaStore.Images.Media.RELATIVE_PATH,
                    Environment.DIRECTORY_PICTURES + "/千律",
                )
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("相册里建不了文件")
        try {
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("写不进相册")
        } catch (e: Exception) {
            try {
                contentResolver.delete(uri, null, null)
            } catch (_: Exception) {
            }
            throw e
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // 到这一步才对别的 app 可见，免得别人扫到半张图
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
        }
        return uri.toString()
    }

    /** 拉起 B 站客户端。先用包名查一遍，再拿 scheme 兜底。 */
    private fun openBili(): Boolean {
        val tip = "在 B 站里点「扫一扫」→ 右上角相册 → 选刚存的那张图"
        for (pkg in listOf("tv.danmaku.bili", "tv.danmaku.bilibilihd")) {
            val launch = packageManager.getLaunchIntentForPackage(pkg) ?: continue
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            // 先弹再跳：跳过去之后本应用就退到后台了，那会儿的 Toast 会被系统吞掉
            toast(tip)
            try {
                startActivity(launch)
                return true
            } catch (_: Exception) {
            }
        }
        return try {
            toast(tip)
            startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse("bilibili://")).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun toast(text: String) {
        try {
            Toast.makeText(this, text, Toast.LENGTH_LONG).show()
        } catch (_: Exception) {
        }
    }

    private fun notificationStatus(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return "notRequired"
        val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        return if (granted) "granted" else "denied"
    }

    private fun requestNotification(result: MethodChannel.Result) {
        if (notificationStatus() != "denied") {
            result.success(true)
            return
        }
        if (notifyResult != null) {
            result.error("busy", "上一次请求还没结束", null)
            return
        }
        notifyResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), requestNotify)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == requestNotify) {
            val result = notifyResult
            notifyResult = null
            result?.success(
                grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED,
            )
            return
        }
        if (requestCode == requestStorage) {
            val result = qrResult
            val bytes = qrBytes
            val name = qrName
            qrResult = null
            qrBytes = null
            qrName = null
            if (result == null) return
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                result.error("no_permission", "没给存储权限，图片存不进相册", null)
                return
            }
            if (bytes == null) {
                result.error("bad_args", "图片弄丢了，再点一次试试", null)
                return
            }
            try {
                result.success(writeQr(bytes, name ?: "qianlv_qr.png"))
            } catch (e: Exception) {
                result.error("save_failed", e.message ?: "存进相册失败", null)
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    /// 对照实验：发一条最普通的通知（不用 MediaStyle，按钮图标用系统自带的）。
    /// 这条要是也不显示按钮，说明系统把这应用的通知动作整个掐了；
    /// 要是能看到按钮，那问题就出在 MediaStyle 这条路上。
    private fun sendPlainTest() {
        ensureChannel()
        val pending = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle("测试：普通三键通知")
            .setContentText("这条能看到按钮吗")
            .setOngoing(true)
        for ((icon, label) in listOf(
            android.R.drawable.ic_media_previous to "上一首",
            android.R.drawable.ic_media_play to "播放",
            android.R.drawable.ic_media_next to "下一首",
        )) {
            builder.addAction(NotificationCompat.Action(icon, label, pending))
        }
        try {
            androidx.core.app.NotificationManagerCompat.from(this).notify(9002, builder.build())
        } catch (_: SecurityException) {
        }
    }

    /// 诊断用：把和播放通知有关的所有可见状态拼成一段文本。
    /// 只读，不改任何东西，出问题让用户贴回来就能定位。
    private fun diagNotifications(): String {
        val sb = StringBuilder()
        sb.append("Android ").append(Build.VERSION.RELEASE)
            .append(" (API ").append(Build.VERSION.SDK_INT).append(")\n")
        sb.append(Build.MANUFACTURER).append(' ').append(Build.MODEL).append('\n')
        sb.append("ROM ").append(Build.DISPLAY).append('\n')

        val nm = getSystemService(NotificationManager::class.java)
        sb.append("通知总开关 ").append(nm.areNotificationsEnabled()).append('\n')
        val ch = nm.getNotificationChannel(CHANNEL_ID)
        sb.append("渠道 ").append(CHANNEL_ID.substringAfterLast('.'))
            .append(" 重要性=").append(ch?.importance ?: -1).append('\n')

        val am = getSystemService(android.app.ActivityManager::class.java)
        val svc = am.getRunningServices(200)
            .firstOrNull { it.service.className.contains("audioservice", ignoreCase = true) }
        sb.append("音频服务 ")
            .append(
                when {
                    svc == null -> "没在跑"
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && svc.foreground -> "前台服务"
                    else -> "在跑但非前台"
                },
            ).append('\n')

        sb.append("--- 当前通知 ---\n")
        val list = nm.activeNotifications
        if (list.isEmpty()) sb.append("（一条都没有）\n")
        for (sbn in list) {
            val n = sbn.notification
            sb.append("id=").append(sbn.id)
                .append(" ch=").append(n.channelId?.substringAfterLast('.'))
                .append('\n')
            sb.append("  标题 ").append(n.extras.getCharSequence("android.title") ?: "-").append('\n')
            sb.append("  actions=").append(n.actions?.size ?: 0)
            sb.append(" 常驻=").append((n.flags and Notification.FLAG_ONGOING_EVENT) != 0)
                .append('\n')
            // 三个按钮各自的图标资源名。资源解析不出来时按钮会「有动作但画不出图」，
            // 表现就是一片空白，值得单独看一眼。
            val acts = n.actions
            if (acts != null && acts.isNotEmpty()) {
                val desc = acts.joinToString(" | ") { a ->
                    val name = try {
                        resources.getResourceName(a.icon).substringAfterLast('/')
                    } catch (_: Exception) {
                        "id=${a.icon}"
                    }
                    "${a.title}=$name"
                }
                sb.append("  动作图标 ").append(desc).append('\n')
            }
            val tpl = n.extras.getString("android.template") ?: "无"
            sb.append("  模板 ").append(if (tpl.contains("Media")) "MediaStyle" else tpl).append('\n')
            sb.append("  类别 ").append(n.category ?: "无").append('\n')
            sb.append("  会话 ")
                .append(if (n.extras.get("android.mediaSession") != null) "已绑定" else "没绑")
                .append('\n')
            sb.append("  大图 ")
                .append(if (n.extras.get("android.largeIcon") != null) "有" else "无")
                .append('\n')
        }
        return sb.toString()
    }

    private fun sendTestNotification() {
        ensureChannel()
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle("千律")
            .setContentText("看到这条说明通知是通的，能收到就点掉吧")
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
        try {
            androidx.core.app.NotificationManagerCompat.from(this).notify(9001, notification)
        } catch (_: SecurityException) {
            // 没授权就算了，UI 那边会引导去开
        }
    }

    private fun openNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(
                Settings.EXTRA_APP_PACKAGE,
                packageName,
            )
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName"),
            )
        }
        try {
            startActivity(intent)
        } catch (_: Exception) {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName"),
                ),
            )
        }
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("busy", "上一次选择还没结束", null)
            return
        }
        pendingResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        try {
            startActivityForResult(intent, requestTree)
        } catch (e: Exception) {
            pendingResult = null
            result.error("no_picker", e.message, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == requestTree) {
            val result = pendingResult
            pendingResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                result?.success(null)
                return
            }
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                )
            } catch (_: Exception) {
            }
            result?.success(uri.toString())
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun copyFile(treeUriStr: String, path: String, name: String): String {
        val src = File(path)
        require(src.exists()) { "源文件不存在" }
        val treeUri = Uri.parse(treeUriStr)
        val parentDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val parent = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)
        val mime = if (name.endsWith(".mp3", ignoreCase = true)) "audio/mpeg" else "audio/mp4"

        // 同名先删，避免系统自动改名为「名字 (1).m4a」
        deleteExisting(treeUri, parentDocId, name)

        val newUri = DocumentsContract.createDocument(contentResolver, parent, mime, name)
            ?: throw IllegalStateException("无法在目标文件夹创建文件")
        contentResolver.openOutputStream(newUri)?.use { out ->
            src.inputStream().use { input -> input.copyTo(out, 64 * 1024) }
        } ?: throw IllegalStateException("无法写入目标文件夹")
        return newUri.toString()
    }

    /** m4a → mp3，解码用 MediaCodec，编码用包里的 LAME */
    private fun exportMp3(
        treeUriStr: String,
        path: String,
        name: String,
        title: String,
        artist: String,
        coverPath: String?,
    ): String {
        val src = File(path)
        require(src.exists()) { "源文件不存在" }
        val treeUri = Uri.parse(treeUriStr)
        val parentDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val parent = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)

        deleteExisting(treeUri, parentDocId, name)

        val newUri = DocumentsContract.createDocument(contentResolver, parent, "audio/mpeg", name)
            ?: throw IllegalStateException("无法在目标文件夹创建文件")
        try {
            Mp3Encoder.transcode(
                source = src,
                target = newUri,
                resolver = contentResolver,
                title = title.ifEmpty { name.removeSuffix(".mp3") },
                artist = artist,
                cover = coverPath?.takeIf { it.isNotEmpty() }?.let { File(it) },
            )
        } catch (e: Exception) {
            // 失败就别在用户文件夹里留半截文件
            try {
                DocumentsContract.deleteDocument(contentResolver, newUri)
            } catch (_: Exception) {
            }
            throw e
        }
        return newUri.toString()
    }

    private fun deleteExisting(treeUri: Uri, parentDocId: String, name: String) {
        try {
            val childrenUri =
                DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
            contentResolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                ),
                null,
                null,
                null,
            )?.use { cursor ->
                while (cursor.moveToNext()) {
                    if (cursor.getString(1) == name) {
                        val docUri = DocumentsContract.buildDocumentUriUsingTree(
                            treeUri,
                            cursor.getString(0),
                        )
                        DocumentsContract.deleteDocument(contentResolver, docUri)
                        break
                    }
                }
            }
        } catch (_: Exception) {
        }
    }
}
