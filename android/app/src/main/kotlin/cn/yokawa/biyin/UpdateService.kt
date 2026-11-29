package cn.yokawa.biyin

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * 下载更新时的那条通知。
 *
 * 下载本身跑在 Dart 侧（dio），这里只做三件事：挂前台服务让系统别把进程
 * 回收、把进度画成通知、接住「取消」和「点开」两个动作。
 *
 * 用户关掉下载面板、切到别的应用，这条通知都还在——因为它是前台服务，
 * 不跟着页面走。
 */
class UpdateService : Service() {

    companion object {
        /// 和 MainActivity 里建的渠道保持一致
        const val CHANNEL_ID = "cn.yokawa.biyin.channel.update.v1"
        const val CHANNEL_DONE = "cn.yokawa.biyin.channel.update.done.v1"
        const val NOTIF_ID = 2311
        const val NOTIF_DONE_ID = 2312
        const val ACTION_CANCEL = "cn.yokawa.biyin.action.UPDATE_CANCEL"

        private var instance: UpdateService? = null

        fun ensureChannels(ctx: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = ctx.getSystemService(NotificationManager::class.java) ?: return

            // 进度条不能发声，切进度的 400ms 一次会把人吵死
            val progress = NotificationChannel(
                CHANNEL_ID,
                "下载更新",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "应用内下载新版本时的进度"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            }
            manager.createNotificationChannel(progress)

            // 「下载完成」要能主动浮到最上层，所以是 HIGH；但同样静音
            val done = NotificationChannel(
                CHANNEL_DONE,
                "下载完成",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "新版本下载完成，点一下安装"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            }
            manager.createNotificationChannel(done)
        }

        fun start(ctx: Context, fileName: String, total: Int) {
            ensureChannels(ctx)
            val intent = Intent(ctx, UpdateService::class.java).apply {
                putExtra("fileName", fileName)
                putExtra("total", total)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ctx.startForegroundService(intent)
            } else {
                ctx.startService(intent)
            }
        }

        fun progress(ctx: Context, received: Int, total: Int) {
            val svc = instance ?: return
            try {
                NotificationManagerCompat.from(ctx)
                    .notify(NOTIF_ID, svc.buildProgress(received, total))
            } catch (_: Exception) {
            }
        }

        /**
         * 下载完成。
         *
         * app 在前台就直接把安装界面拉起来——这是用户最顺的一条路。
         * 在后台则发一条可点的通知，带 fullScreenIntent 试着浮上来；
         * Android 10 起后台启动 Activity 受限，浮不上来就退化成普通通知，
         * 用户点一下照样装。
         */
        fun done(ctx: Context, path: String, fileName: String) {
            val svc = instance
            instance = null
            svc?.detachForeground()

            if (MainActivity.isForeground) {
                val err = MainActivity.launchInstaller(ctx, path)
                if (err == null) {
                    svc?.stopSelf()
                    return
                }
                // 前台却没弹出来，必须让用户知道为什么，不然就是「点了没反应」
                MainActivity.toast(ctx, err)
            }

            postDone(ctx, path, fileName)
            svc?.stopSelf()
        }

        fun cancelForeground(ctx: Context) {
            val svc = instance
            instance = null
            svc?.detachForeground()
            try {
                NotificationManagerCompat.from(ctx).cancel(NOTIF_ID)
            } catch (_: Exception) {
            }
            svc?.stopSelf()
        }

        private fun postDone(ctx: Context, path: String, fileName: String) {
            ensureChannels(ctx)
            val open = Intent(ctx, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("installApkPath", path)
            }
            val pi = PendingIntent.getActivity(
                ctx,
                NOTIF_DONE_ID,
                open,
                PendingIntent.FLAG_UPDATE_CURRENT or pendingFlags(),
            )
            val notif = NotificationCompat.Builder(ctx, CHANNEL_DONE)
                .setSmallIcon(R.drawable.ic_stat_music)
                .setContentTitle("千律 下载完成")
                .setContentText("$fileName 已就绪，点一下安装")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_STATUS)
                .setAutoCancel(true)
                .setContentIntent(pi)
                .setFullScreenIntent(pi, true)
                .build()
            try {
                NotificationManagerCompat.from(ctx).notify(NOTIF_DONE_ID, notif)
            } catch (_: Exception) {
            }
        }

        private fun pendingFlags(): Int =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
    }

    private var fileName = "新版本"
    private var total = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            // 让 Dart 侧把下载停掉，界面上也好显示「已取消」
            MainActivity.sendToDart("cancelUpdate")
            return START_NOT_STICKY
        }

        fileName = intent?.getStringExtra("fileName") ?: fileName
        total = intent?.getIntExtra("total", 0) ?: 0

        val notif = buildProgress(0, total)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(NOTIF_ID, notif)
        }
        return START_NOT_STICKY
    }

    private fun buildProgress(received: Int, total: Int): Notification {
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle("正在下载 $fileName")
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(openPanelIntent())

        if (total > 0) {
            val pct = (received.toLong() * 100 / total).toInt().coerceIn(0, 100)
            builder.setProgress(100, pct, false)
            builder.setContentText("$pct% · ${mb(received)} / ${mb(total)}")
        } else {
            builder.setProgress(0, 0, true)
            builder.setContentText(mb(received))
        }

        // 图标必须给。EMUI 遇到 icon=0 的动作会把整个按钮丢掉，
        // 播放通知那一轮就是栽在这上面。
        builder.addAction(
            R.drawable.ic_media_close,
            "取消",
            cancelIntent(),
        )
        return builder.build()
    }

    private fun openPanelIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("openUpdatePanel", true)
        }
        return PendingIntent.getActivity(
            this,
            NOTIF_ID,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or pendingFlags(),
        )
    }

    private fun cancelIntent(): PendingIntent {
        val intent = Intent(this, UpdateService::class.java).apply {
            action = ACTION_CANCEL
        }
        return PendingIntent.getService(
            this,
            NOTIF_ID + 1,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or pendingFlags(),
        )
    }

    /// 退出前台但保留通知？不要——下载结束就该收掉这条，别占着位子。
    private fun detachForeground() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun mb(bytes: Int): String {
        val m = bytes.toLong() * 100 / (1024L * 1024L) / 100.0
        return String.format("%.1f MB", m)
    }
}
