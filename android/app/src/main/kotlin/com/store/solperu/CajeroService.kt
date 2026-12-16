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
import android.os.HandlerThread
import android.os.IBinder
import android.os.PowerManager
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/** Cajero: consulta los pagos nuevos de la tienda y los anuncia aunque la app esté cerrada o la pantalla apagada. */
class CajeroService : Service() {
    private val hilo = HandlerThread("cajero")
    private lateinit var handler: Handler
    private var wake: PowerManager.WakeLock? = null
    private var idToken = ""
    private var tokenDe = 0L
    private var refreshUsado = ""
    private var cupoDe = 0L

    private val tick = object : Runnable {
        override fun run() {
            var espera = 15_000L
            try { revisar() } catch (_: Exception) { idToken = ""; espera = 30_000L }
            handler.postDelayed(this, espera)
        }
    }

    override fun onCreate() {
        super.onCreate()
        val n = aviso()
        if (Build.VERSION.SDK_INT >= 34) startForeground(4102, n, 0x40000000) // SPECIAL_USE
        else startForeground(4102, n)
        // Mantiene el procesador activo con la pantalla apagada.
        wake = (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "solperu:cajero").also { it.acquire() }
        hilo.start()
        handler = Handler(hilo.looper)
        handler.post(tick)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int) = START_STICKY
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        hilo.quitSafely()
        wake?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }

    private fun aviso(): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(
                NotificationChannel("solperu_cajero", "Caja activa", NotificationManager.IMPORTANCE_LOW))
        }
        val abrir = PendingIntent.getActivity(this, 3,
            packageManager.getLaunchIntentForPackage(packageName) ?: Intent(),
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0))
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "solperu_cajero") else Notification.Builder(this)
        return b.setSmallIcon(R.drawable.ic_stat)
            .setContentTitle("Caja activa")
            .setContentText("Esperando pagos de la tienda")
            .setOngoing(true)
            .setContentIntent(abrir)
            .build()
    }

    private fun post(url: String, cuerpo: String, tipo: String, auth: String? = null): String {
        val c = URL(url).openConnection() as HttpURLConnection
        try {
            c.requestMethod = "POST"
            c.connectTimeout = 15_000
            c.readTimeout = 15_000
            c.doOutput = true
            c.setRequestProperty("Content-Type", tipo)
            if (auth != null) c.setRequestProperty("Authorization", "Bearer $auth")
            c.outputStream.use { it.write(cuerpo.toByteArray()) }
            if (c.responseCode != 200) throw Exception("HTTP ${c.responseCode}")
            return c.inputStream.bufferedReader().use { it.readText() }
        } finally { c.disconnect() }
    }

    private fun revisar() {
        val prefs = getSharedPreferences("intis", MODE_PRIVATE)
        val refresh = prefs.getString("caja_token", "") ?: ""
        val negocio = prefs.getString("caja_negocio", "") ?: ""
        if (refresh.isEmpty() || negocio.isEmpty() || Cupo.expulsado(this)) { stopSelf(); return }

        if (idToken.isEmpty() || refresh != refreshUsado || System.currentTimeMillis() - tokenDe > 45 * 60_000) {
            val r = post("https://securetoken.googleapis.com/v1/token?key=$API_KEY",
                "grant_type=refresh_token&refresh_token=" + URLEncoder.encode(refresh, "UTF-8"),
                "application/x-www-form-urlencoded")
            idToken = JSONObject(r).getString("id_token")
            tokenDe = System.currentTimeMillis()
            refreshUsado = refresh
        }

        // Cupo de celulares: cada minuto se confirma que este celular sigue autorizado.
        if (System.currentTimeMillis() - cupoDe > 60_000) {
            cupoDe = System.currentTimeMillis()
            if (!Cupo.vigente(this, negocio, idToken)) { Cupo.revocar(this); stopSelf(); return }
        }

        val ultima = prefs.getString("caja_ultima", "") ?: ""
        val consulta = JSONObject()
            .put("from", JSONArray().put(JSONObject().put("collectionId", "pagos")))
            .put("orderBy", JSONArray().put(JSONObject()
                .put("field", JSONObject().put("fieldPath", "fecha_hora")).put("direction", "DESCENDING")))
            .put("limit", if (ultima.isEmpty()) 1 else 5)
        if (ultima.isNotEmpty()) consulta.put("where", JSONObject().put("fieldFilter", JSONObject()
            .put("field", JSONObject().put("fieldPath", "fecha_hora"))
            .put("op", "GREATER_THAN")
            .put("value", JSONObject().put("stringValue", ultima))))

        val filas = JSONArray(post("$DOCS/negocios/$negocio:runQuery",
            JSONObject().put("structuredQuery", consulta).toString(), "application/json", idToken))
        val pagos = (0 until filas.length()).mapNotNull {
            filas.getJSONObject(it).optJSONObject("document")?.getJSONObject("fields")
        }
        fun texto(f: JSONObject, k: String): String {
            val v = f.optJSONObject(k) ?: return ""
            return v.opt(v.keys().next()).toString()
        }
        // La primera vez solo se marca el punto de partida, para no leer pagos antiguos.
        if (ultima.isNotEmpty()) {
            for (f in pagos.reversed()) {
                val p = JSONObject()
                    .put("issuer", texto(f, "emisor"))
                    .put("wallet", texto(f, "billetera"))
                    .put("amount", texto(f, "monto").toDoubleOrNull() ?: 0.0)
                Announcer.announce(this, p, texto(f, "codigo_aprobacion"))
            }
        }
        val nueva = pagos.firstOrNull()?.let { texto(it, "fecha_hora") } ?: ultima.ifEmpty { "0" }
        // No se guarda si la sesión cambió mientras se consultaba.
        if (prefs.getString("caja_token", "") == refresh) prefs.edit().putString("caja_ultima", nueva).apply()
    }

    companion object {
        private const val API_KEY = "AIzaSyBUx5J1AJi_cXFRRTgC5ze0LTdcOGD8RyM" // igual que lib/api.dart
        private const val DOCS = "https://firestore.googleapis.com/v1/projects/solperu/databases/(default)/documents"

        /** Inicia el servicio si hay un cajero con sesión; lo detiene si no. */
        fun sync(ctx: Context) {
            val token = ctx.getSharedPreferences("intis", Context.MODE_PRIVATE).getString("caja_token", "") ?: ""
            val i = Intent(ctx, CajeroService::class.java)
            try {
                if (token.isEmpty()) ctx.stopService(i)
                else if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i)
                else ctx.startService(i)
            } catch (_: Exception) { } // Android puede negar el inicio en segundo plano; se reintenta luego.
        }
    }
}
