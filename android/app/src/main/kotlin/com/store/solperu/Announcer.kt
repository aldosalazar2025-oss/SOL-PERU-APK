package com.store.solperu

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Build
import android.speech.tts.TextToSpeech
import org.json.JSONObject
import java.util.Locale

/** Avisa cada pago validado: notificación tipo Yape + voz ("Roxana yapeó 2 soles exitosamente"). */
object Announcer {
    private var tts: TextToSpeech? = null
    private var ready = false
    private val pending = ArrayList<String>()

    private fun voiceOn(ctx: Context) =
        !ctx.getSharedPreferences("intis", Context.MODE_PRIVATE).getBoolean("flag_voice_off", false)

    // ── Texto ──
    private fun spokenAmount(a: Double): String {
        val cents = Math.round(a * 100); val sol = cents / 100; val c = (cents % 100).toInt()
        val soles = if (sol == 1L) "1 sol" else "$sol soles"
        val cent = if (c == 1) "1 céntimo" else "$c céntimos"
        return when { sol == 0L -> cent; c == 0 -> soles; else -> "$soles con $cent" }
    }

    private fun cleanName(s: String): String {
        val n = s.replace("*", "").replace(".", " ").replace(Regex("\\s+"), " ").trim()
        // El cajero recibe "No identificado" cuando el pago no traía nombre: no se lee en voz alta.
        return if (n.equals("No identificado", ignoreCase = true)) "" else n
    }

    private fun verb(wallet: String): String {
        val w = wallet.lowercase()
        return when { "yape" in w -> "yapeó"; "plin" in w -> "plineó"; else -> "pagó" }
    }

    fun phrase(p: JSONObject): String {
        val name = cleanName(p.optString("issuer"))
        val amount = spokenAmount(p.optDouble("amount"))
        return if (name.isEmpty()) "Pago de $amount recibido exitosamente"
        else "$name ${verb(p.optString("wallet"))} $amount exitosamente"
    }

    private fun shortText(p: JSONObject): String {
        val name = cleanName(p.optString("issuer"))
        val amount = "S/ %.2f".format(p.optDouble("amount"))
        return if (name.isEmpty()) "Pago recibido de $amount" else "$name ${verb(p.optString("wallet"))} $amount"
    }

    // ── Entrada principal ──
    fun announce(ctx: Context, p: JSONObject, op: String) {
        try { notifyPayment(ctx, p, op) } catch (_: Exception) { }
        try { if (voiceOn(ctx)) speak(ctx, phrase(p)) } catch (_: Exception) { }
    }

    // ── Notificación ──
    private fun notifyPayment(ctx: Context, p: JSONObject, op: String) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val silent = voiceOn(ctx) // si habla, la notificación no suena (solo vibra) para no duplicar
        val chId = if (silent) "intis_pay_silent" else "intis_pay_sound"
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(chId, if (silent) "Pagos validados (con voz)" else "Pagos validados (con sonido)",
                NotificationManager.IMPORTANCE_HIGH)
            if (silent) ch.setSound(null, null)
            ch.enableVibration(true)
            nm.createNotificationChannel(ch)
        }
        val open = (ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: Intent())
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        val pi = PendingIntent.getActivity(ctx, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0))
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, chId) else Notification.Builder(ctx)
        val text = shortText(p)
        @Suppress("DEPRECATION")
        val n = b.setContentTitle("✔ Pago validado exitosamente")
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText("$text\n${p.optString("wallet")} · $op"))
            .setSmallIcon(R.drawable.ic_stat)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .also { if (Build.VERSION.SDK_INT < 26) it.setPriority(Notification.PRIORITY_HIGH) }
            .build()
        nm.notify(10_000 + (op.filter { it.isDigit() }.toIntOrNull() ?: 0) % 100_000, n)
    }

    // ── Voz ──
    // Velocidad fija: en algunos celulares la velocidad por defecto del sistema es altísima
    // y la voz no se entiende. Al fijarla aquí, todos los equipos hablan igual de claro.
    private const val RATE = 0.8f
    private const val PITCH = 1.0f

    private fun pickLanguage(t: TextToSpeech) {
        val tries = listOf(Locale("es", "PE"), Locale("es", "MX"), Locale("es", "US"), Locale("es", "ES"), Locale("es"))
        for (l in tries) {
            val r = try { t.setLanguage(l) } catch (_: Exception) { TextToSpeech.LANG_NOT_SUPPORTED }
            if (r != TextToSpeech.LANG_MISSING_DATA && r != TextToSpeech.LANG_NOT_SUPPORTED) return
        }
    }

    private fun applyVoiceSettings(t: TextToSpeech) {
        try { t.setSpeechRate(RATE) } catch (_: Exception) { }
        try { t.setPitch(PITCH) } catch (_: Exception) { }
    }

    /** Devuelve true si se pudo iniciar la voz; false si el celular no tiene motor de voz. */
    @Synchronized
    fun speak(ctx: Context, text: String): Boolean {
        val app = ctx.applicationContext
        try {
            if (tts == null) {
                ready = false
                var created: TextToSpeech? = null
                created = TextToSpeech(app) { status ->
                    synchronized(this) {
                        val t = created
                        if (status == TextToSpeech.SUCCESS && t != null) {
                            pickLanguage(t)
                            try {
                                t.setAudioAttributes(AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_MEDIA)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                            } catch (_: Exception) { }
                            applyVoiceSettings(t)
                            ready = true
                            pending.forEach { t.speak(it, TextToSpeech.QUEUE_ADD, null, "p${System.nanoTime()}") }
                            pending.clear()
                        } else {
                            try { t?.shutdown() } catch (_: Exception) { }
                            tts = null; ready = false; pending.clear()
                        }
                    }
                }
                tts = created
            }
            val t = tts ?: return false
            if (ready) {
                applyVoiceSettings(t) // se reaplica siempre: algunos motores reinician la velocidad
                val r = t.speak(text, TextToSpeech.QUEUE_ADD, null, "p${System.nanoTime()}")
                if (r == TextToSpeech.ERROR) { // motor caído: se recrea en el próximo aviso
                    try { t.shutdown() } catch (_: Exception) { }
                    tts = null; ready = false
                    return false
                }
            } else pending.add(text)
            return true
        } catch (_: Exception) {
            tts = null; ready = false
            return false
        }
    }
}
