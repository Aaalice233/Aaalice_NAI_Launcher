package com.aaalice.nai_launcher

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/** Lets generation, Agent runs, image processing and cloud backups go on in the background. */
class GenerationForegroundService : Service() {
    companion object {
        private const val logTag = "ForegroundTask"
        private const val channelId = "image_generation"
        private const val notificationId = 4101
        private const val imageProcessingTask = "imageProcessing"
        private const val cloudBackupTask = "cloudBackup"

        /** What the notification names. Empty once every task has ended. */
        private var tasks = emptySet<String>()

        /** The service while it is in the foreground. */
        private var active: GenerationForegroundService? = null

        /** Called when Android ends the service before its tasks have ended. */
        var onInterrupted: (() -> Unit)? = null

        fun start(context: Context, tasks: Set<String>) {
            val intent = Intent(context, GenerationForegroundService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
            this.tasks = tasks
        }

        fun update(tasks: Set<String>) {
            this.tasks = tasks
            active?.showTasks()
        }

        fun stop() {
            tasks = emptySet()
            // Android kills an app that stops a service on its way to the foreground.
            // Such a service finds no tasks when it arrives and stops itself.
            active?.finish()
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            startForeground(notificationId, buildNotification())
        } catch (error: IllegalStateException) {
            // Android 12 refuses this in the background, Android 15 also after the
            // daily limit.
            Log.w(logTag, "The service may not enter the foreground", error)
            interrupt()
            return START_NOT_STICKY
        }
        active = this
        if (tasks.isEmpty()) finish() else acquireWakeLock()
        return START_NOT_STICKY
    }

    /** Android 15 kills the app unless the service stops at its daily limit. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        Log.w(logTag, "The service has reached its daily limit")
        interrupt()
    }

    private fun interrupt() {
        finish()
        onInterrupted?.invoke()
    }

    private fun finish() {
        active = null
        stopSelf()
    }

    override fun onDestroy() {
        if (active === this) active = null
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val powerManager = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "$packageName:image_generation",
        ).apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            channelId,
            getString(R.string.generation_notification_channel),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = getString(R.string.generation_notification_channel_description)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun showTasks() {
        getSystemService(NotificationManager::class.java)
            .notify(notificationId, buildNotification())
    }

    private fun buildNotification(): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val (title, text) = when {
            tasks.size > 1 ->
                R.string.combined_notification_title to
                    R.string.combined_notification_text
            cloudBackupTask in tasks ->
                R.string.cloud_backup_notification_title to
                    R.string.cloud_backup_notification_text
            imageProcessingTask in tasks ->
                R.string.image_processing_notification_title to
                    R.string.image_processing_notification_text
            else ->
                R.string.generation_notification_title to
                    R.string.generation_notification_text
        }
        return builder
            .setSmallIcon(R.drawable.ic_generation_notification)
            .setContentTitle(getString(title))
            .setContentText(getString(text))
            .setContentIntent(contentIntent)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .build()
    }
}
