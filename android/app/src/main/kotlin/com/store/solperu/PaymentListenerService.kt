package com.store.solperu

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

class PaymentListenerService : NotificationListenerService() {

    private val seen = HashMap<String, Long>()

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        // 1) Solo las apps que el dueño activó en la pestaña "Apps". Las demás se ignoran por completo.
        val prefs = getSharedPreferences("intis", MODE_PRIVATE)
        // Otro celular ocupó el lugar de este (cupo de dispositivos): no se captura ni se anuncia nada.
        if (prefs.getBoolean("cupo_expulsado", false)) return
        val monitored = prefs.getStringSet("monitored", emptySet()) ?: emptySet()
        if (sbn.packageName !in monitored) return
        if (sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return

        // 2) Texto completo de la notificación (título + cuerpo + líneas)
        val ex = sbn.notification.extras
        val title = (ex.getCharSequence(Notification.EXTRA_TITLE_BIG)
            ?: ex.getCharSequence(Notification.EXTRA_TITLE))?.toString()?.trim() ?: ""
        val parts = LinkedHashSet<String>()
        listOf(Notification.EXTRA_BIG_TEXT, Notification.EXTRA_TEXT,
            Notification.EXTRA_SUB_TEXT, Notification.EXTRA_SUMMARY_TEXT).forEach { k ->
            ex.getCharSequence(k)?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let { parts.add(it) }
        }
        ex.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.forEach {
            it?.toString()?.trim()?.takeIf { s -> s.isNotEmpty() }?.let { s -> parts.add(s) }
        }
        val body = parts.joinToString(" ")

        // Evita duplicados (re-publicaciones de la misma notificación en pocos segundos)
        val key = "${sbn.packageName}|$title|$body"
        val now = System.currentTimeMillis()
        synchronized(seen) {
            seen.entries.removeAll { now - it.value > 10_000 }
            if (seen.containsKey(key)) return
            seen[key] = now
        }

        val p = parse(sbn.packageName, title, body) ?: return
        // Dedupe persistente (sobrevive a reinicios del servicio y a "Limpiar") + código único OPxxxxxx
        val instanceKey = "I:${sbn.packageName}|${sbn.postTime}|${(title + body).hashCode()}"
        val contentKey = "C:${p.optString("wallet")}|${p.optDouble("amount")}|${p.optString("issuer")}|${p.optString("code")}"
        val op = register(this, p, instanceKey, contentKey) ?: return
        Announcer.announce(this, p, op)
        Thread {
            val ok = send(prefs.getString("baseUrl", "") ?: "", prefs.getString("token", "") ?: "", p)
            if (ok) setStatus(this, op, "enviado")
        }.start()
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        try { KeepAliveService.start(this) } catch (_: Exception) { }
    }

    private fun appLabel(pkg: String): String = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) { pkg }

    // Nombre: palabras que empiezan en mayúscula (acepta MAYÚSCULAS, "Q." y nombres enmascarados con *)
    private val name = """(\p{Lu}[\p{L}.'*-]*(?: \p{Lu}[\p{L}.'*-]*){0,4})"""

    // Notificaciones de pago RECIBIDO
    private val incoming = Regex("""(?i)(te (envi[óo]|yape[óo]|plini?e?[óo]?|transfiri[óo]|pag[óo]|deposit[óo]|abon[óo]|lleg[óo])|te han (enviado|transferido|yapeado|depositado)|te (enviaron|transfirieron|depositaron|abonaron|yapearon)|has recibido|ha recibido|recibiste|pago recibido|yape recibido|plin recibido|transferencia recibida|abono|dep[óo]sito|ingreso|cobro)""")
    // Notificaciones de pago ENVIADO u otras operaciones propias: se ignoran
    private val outgoing = Regex("""(?i)(yapeaste|plineaste|enviaste|transferiste|pagaste|retiraste|compraste|realizaste|recargaste)""")

    private val amountRx = Regex("""(?:S/\.?|PEN)\s?([0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{1,2})?|[0-9]+(?:[.,][0-9]{1,2})?)""")
    private val verbs = """(?:envi[óo]|yape[óo]|plin[óo]|transfiri[óo]|pag[óo]|deposit[óo]|abon[óo]|ha enviado|ha transferido|te ha yapeado)"""
    private val nameRx = listOf(
        Regex("""$name te $verbs"""),
        Regex("""(?i:recibiste|has recibido|ha recibido|recibido|transferencia|yape|plin)[^\n]*?\b(?i:de|desde)\s+$name"""),
        Regex("""(?i:de parte de|remitente:?|enviado por|origen:?|emisor:?)\s*$name""")
    )
    private val codeRx = Regex("""(?i)c[óo]d(?:igo)?\.?(?:\s+de)?(?:\s+(?:seguridad|aprobaci[óo]n|operaci[óo]n))?[^0-9]{0,15}([0-9]{3,})""")

    private fun findName(title: String, body: String): String {
        // Primero en el cuerpo (ahí suele venir "NOMBRE te envió un pago"), luego en el título.
        for (src in listOf(body, title, "$title $body")) {
            nameRx.firstNotNullOfOrNull { it.find(src)?.groupValues?.get(1) }?.let { return it.trim() }
        }
        return ""
    }

    private fun parse(pkg: String, title: String, body: String): JSONObject? {
        val all = "$title $body"
        if (outgoing.containsMatchIn(all) && !incoming.containsMatchIn(all.replace(outgoing, ""))) return null
        if (!incoming.containsMatchIn(all)) return null
        val raw = amountRx.find(all)?.groupValues?.get(1) ?: return null
        val amount = normalizeAmount(raw) ?: return null
        val issuer = findName(title, body)
        val code = codeRx.find(all)?.groupValues?.get(1) ?: ""
        return JSONObject().put("wallet", appLabel(pkg)).put("amount", amount)
            .put("issuer", issuer).put("code", code)
            .put("text", all.take(160))
            .put("package", pkg).put("time", System.currentTimeMillis())
    }

    private fun normalizeAmount(s: String): Double? {
        var v = s
        val lastDot = v.lastIndexOf('.'); val lastComma = v.lastIndexOf(',')
        v = when {
            lastDot >= 0 && lastComma >= 0 ->
                if (lastDot > lastComma) v.replace(",", "") else v.replace(".", "").replace(',', '.')
            lastComma >= 0 -> if (v.length - lastComma - 1 == 3) v.replace(",", "") else v.replace(',', '.')
            lastDot >= 0 -> if (v.length - lastDot - 1 == 3) v.replace(".", "") else v
            else -> v
        }
        return v.toDoubleOrNull()
    }

    private fun http(url: String, body: String, type: String, token: String?): Pair<Int, String> {
        val c = URL(url).openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.setRequestProperty("Content-Type", type)
        if (token != null) c.setRequestProperty("Authorization", "Bearer $token")
        c.connectTimeout = 15000; c.readTimeout = 15000; c.doOutput = true
        c.outputStream.use { it.write(body.toByteArray()) }
        val code = c.responseCode
        val text = if (code in 200..299) c.inputStream.bufferedReader().use { it.readText() } else ""
        return code to text
    }

    private fun str(v: String) = JSONObject().put("stringValue", v)

    /** Guarda el pago en Firestore (negocios/{id}/pagos) con la sesión de la tienda. */
    private fun send(negocio: String, refresh: String, p: JSONObject): Boolean {
        if (negocio.isEmpty() || refresh.isEmpty()) return false
        return try {
            val (_, auth) = http("https://securetoken.googleapis.com/v1/token?key=AIzaSyBUx5J1AJi_cXFRRTgC5ze0LTdcOGD8RyM",
                "grant_type=refresh_token&refresh_token=" + java.net.URLEncoder.encode(refresh, "UTF-8"),
                "application/x-www-form-urlencoded", null)
            val token = JSONObject(auth).getString("id_token")
            if (!Cupo.vigente(this, negocio, token)) { Cupo.revocar(this); return false }
            val base = "https://firestore.googleapis.com/v1/projects/solperu/databases/(default)/documents/negocios/$negocio"

            // Turno de caja abierto, si hay uno
            val query = """{"structuredQuery":{"from":[{"collectionId":"turnos"}],"where":{"fieldFilter":{"field":{"fieldPath":"estado"},"op":"EQUAL","value":{"stringValue":"abierto"}}},"limit":1}}"""
            val (_, turnos) = http("$base:runQuery", query, "application/json", token)
            val turno = if (turnos.isEmpty()) "" else
                JSONArray(turnos).optJSONObject(0)?.optJSONObject("document")?.optString("name")?.substringAfterLast('/') ?: ""

            val origen = (p.optString("wallet") + " " + p.optString("text")).lowercase()
            val billetera = if ("yape" in origen) "YAPE" else if ("plin" in origen) "PLIN" else "BANCO"
            val iso = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", java.util.Locale.US)
            iso.timeZone = java.util.TimeZone.getTimeZone("UTC")
            val campos = JSONObject()
                .put("negocio_id", str(negocio))
                .put("emisor", str(p.optString("issuer").ifEmpty { "No identificado" }.take(80)))
                .put("billetera", str(billetera))
                .put("monto", JSONObject().put("doubleValue", p.optDouble("amount")))
                .put("codigo_aprobacion", str(p.optString("code").ifEmpty { p.optString("op") }))
                .put("fecha_hora", str(iso.format(java.util.Date(p.optLong("time")))))
                .put("turno_id", if (turno.isEmpty()) JSONObject().put("nullValue", JSONObject.NULL) else str(turno))
                .put("demo", JSONObject().put("booleanValue", false))
            // El id sale del propio aviso: reenviarlo no lo duplica (409 = ya estaba guardado).
            val id = "pag_" + p.optString("package").replace('.', '_') + "_" + p.optLong("time")
            val (code, _) = http("$base/pagos?documentId=$id", JSONObject().put("fields", campos).toString(),
                "application/json", token)
            code in 200..299 || code == 409
        } catch (e: Exception) { false }
    }

    companion object {
        /**
         * Registra el pago si NO es duplicado y le asigna un código de operación único y correlativo
         * (OP000001, OP000002…). El contador y la lista de huellas NO se borran al limpiar el historial,
         * así un código nunca se repite. Devuelve el código, o null si era un duplicado.
         */
        @Synchronized
        fun register(ctx: Context, p: JSONObject, instanceKey: String, contentKey: String): String? {
            val prefs = ctx.getSharedPreferences("intis", MODE_PRIVATE)
            val now = System.currentTimeMillis()
            val fp = try { JSONObject(prefs.getString("dedupe", "{}")) } catch (e: Exception) { JSONObject() }

            // Limpieza: huellas de contenido > 2 min; máximo 500 huellas de instancia (las más nuevas)
            val keys = fp.keys().asSequence().toList()
            for (k in keys) if (k.startsWith("C:") && now - fp.optLong(k) > 120_000) fp.remove(k)
            val inst = fp.keys().asSequence().filter { it.startsWith("I:") }.sortedBy { fp.optLong(it) }.toList()
            if (inst.size > 500) inst.take(inst.size - 500).forEach { fp.remove(it) }

            if (fp.has(instanceKey) || fp.has(contentKey)) return null
            fp.put(instanceKey, now); fp.put(contentKey, now)

            val n = prefs.getLong("op_counter", 0L) + 1
            val op = "OP" + n.toString().padStart(6, '0')
            p.put("op", op)

            val arr = JSONArray(prefs.getString("history", "[]"))
            p.put("status", "pendiente")
            val out = JSONArray().put(p)
            for (i in 0 until minOf(arr.length(), 199)) out.put(arr.get(i))
            prefs.edit().putLong("op_counter", n).putString("dedupe", fp.toString())
                .putString("history", out.toString()).apply()
            return op
        }

        @Synchronized
        fun setStatus(ctx: Context, op: String, status: String) {
            val prefs = ctx.getSharedPreferences("intis", MODE_PRIVATE)
            val arr = JSONArray(prefs.getString("history", "[]"))
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                if (o.optString("op") == op) o.put("status", status)
            }
            prefs.edit().putString("history", arr.toString()).apply()
        }

        fun readHistory(ctx: Context): List<Map<String, Any>> {
            val arr = JSONArray(ctx.getSharedPreferences("intis", MODE_PRIVATE).getString("history", "[]"))
            return (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                mapOf(
                    "op" to o.optString("op"), "wallet" to o.optString("wallet"), "issuer" to o.optString("issuer"),
                    "code" to o.optString("code"), "status" to o.optString("status"),
                    "text" to o.optString("text"),
                    "amount" to o.optDouble("amount"), "time" to o.optLong("time")
                )
            }
        }
    }
}
