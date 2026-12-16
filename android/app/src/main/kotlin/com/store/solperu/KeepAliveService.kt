package com.store.solperu

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.widget.RemoteViews
import org.json.JSONArray
import java.util.Calendar

/**
 * Servicio en primer plano: mantiene viva la app aunque el usuario la minimice o use otras apps
 * y muestra una barra fija en el panel de notificaciones con el resumen del día y botones.
 */
class KeepAliveService : Service() {

    private val handler = Handler(Looper.getMainLooper())
    private var lastKey = ""
    private var cupoDe = 0L

    private val tick = object : Runnable {
        override fun run() {
            try { refresh() } catch (_: Exception) { }
            // Cupo de celulares (dueño): cada minuto, fuera del hilo principal.
            val ahora = System.currentTimeMillis()
            if (ahora - cupoDe > 60_000) {
                cupoDe = ahora
                Thread { Cupo.comprobarDueno(this@KeepAliveService) }.start()
            }
            handler.postDelayed(this, 3000)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createChannel()
        val n = buildNotification()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, 0x40000000) // FOREGROUND_SERVICE_TYPE_SPECIAL_USE
        } else {
            startForeground(NOTIF_ID, n)
        }
        handler.post(tick)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            getSharedPreferences("intis", MODE_PRIVATE).edit().putBoolean("bar_off", true).apply()
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
            else @Suppress("DEPRECATION") stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_REPOST) {
            // El usuario deslizó la barra: se vuelve a mostrar. Solo "EXIT" la cierra.
            try { (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIF_ID, buildNotification()) } catch (_: Exception) { }
            return START_STICKY
        }
        try { refresh() } catch (_: Exception) { }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        super.onDestroy()
    }

    private data class Stats(val total: Double, val count: Int, val last: String)

    private fun stats(): Stats {
        val prefs = getSharedPreferences("intis", MODE_PRIVATE)
        val arr = try { JSONArray(prefs.getString("history", "[]")) } catch (e: Exception) { JSONArray() }
        val start = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        var total = 0.0; var n = 0
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.optLong("time") >= start) { total += o.optDouble("amount", 0.0); n++ }
        }
        val first = arr.optJSONObject(0)
        val last = if (first == null) "Esperando pagos…" else
            "Último: ${first.optString("wallet")} S/ %.2f · ${first.optString("op")}".format(first.optDouble("amount", 0.0))
        return Stats(total, n, last)
    }

    private fun refresh() {
        val s = stats()
        val key = "${s.total}|${s.count}|${s.last}"
        if (key != lastKey) {
            lastKey = key
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIF_ID, buildNotification(s))
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(CHANNEL, "Receptor de pagos", NotificationManager.IMPORTANCE_LOW)
            ch.description = "Barra fija que mantiene activo el validador de pagos"
            ch.setShowBadge(false)
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(ch)
        }
    }

    private fun flags() = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)

    private fun homeIntent(): PendingIntent {
        val i = (packageManager.getLaunchIntentForPackage(packageName) ?: Intent())
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
            .putExtra("go_home", true)
        return PendingIntent.getActivity(this, 0, i, flags())
    }

    private fun serviceIntent(action: String, code: Int): PendingIntent {
        val i = Intent(this, KeepAliveService::class.java).setAction(action)
        return if (Build.VERSION.SDK_INT >= 26) PendingIntent.getForegroundService(this, code, i, flags())
               else PendingIntent.getService(this, code, i, flags())
    }

    private fun buildNotification(s: Stats = stats()): Notification {
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val rv = RemoteViews(packageName, R.layout.notif_bar)
        rv.setTextViewText(R.id.bar_sub, "Hoy: S/ %.2f · %d operaciones".format(s.total, s.count))
        rv.setOnClickPendingIntent(R.id.bar_info, homeIntent())
        rv.setOnClickPendingIntent(R.id.bar_home, homeIntent())
        rv.setOnClickPendingIntent(R.id.bar_exit, serviceIntent(ACTION_STOP, 1))
        @Suppress("DEPRECATION")
        val n = b.setSmallIcon(R.drawable.ic_stat)
            .setCustomContentView(rv)
            .setCustomBigContentView(rv)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(homeIntent())
            .setDeleteIntent(serviceIntent(ACTION_REPOST, 2))
            .also { if (Build.VERSION.SDK_INT < 26) it.setPriority(Notification.PRIORITY_LOW) }
            .build()
        n.flags = n.flags or Notification.FLAG_NO_CLEAR or Notification.FLAG_ONGOING_EVENT
        return n
    }

    companion object {
        private const val CHANNEL = "intis_keepalive"
        private const val NOTIF_ID = 4101
        private const val ACTION_STOP = "com.store.solperu.STOP_BAR"
        private const val ACTION_REPOST = "com.store.solperu.REPOST_BAR"
        @Volatile var appVisible = false

        fun start(ctx: Context) {
            // Si el usuario pulsó "Ocultar barra", no se vuelve a mostrar hasta que abra la app.
            if (ctx.getSharedPreferences("intis", Context.MODE_PRIVATE).getBoolean("bar_off", false)) return
            val i = Intent(ctx, KeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }
    }
}
