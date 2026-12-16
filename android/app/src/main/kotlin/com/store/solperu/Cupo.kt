package com.store.solperu

import android.content.Context
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Cupo de celulares: negocios/{id}/sesiones/{uid}_app guarda los dispositivos permitidos (el más reciente primero).
 * Si otro celular ocupó el lugar de este, se marca "cupo_expulsado" y los servicios dejan de capturar/consultar.
 * Ante cualquier error de red NUNCA se expulsa.
 */
object Cupo {
    private const val API_KEY = "AIzaSyBUx5J1AJi_cXFRRTgC5ze0LTdcOGD8RyM" // igual que lib/api.dart
    private const val DOCS = "https://firestore.googleapis.com/v1/projects/solperu/databases/(default)/documents"

    fun expulsado(ctx: Context): Boolean =
        ctx.getSharedPreferences("intis", Context.MODE_PRIVATE).getBoolean("cupo_expulsado", false)

    fun revocar(ctx: Context) {
        ctx.getSharedPreferences("intis", Context.MODE_PRIVATE).edit().putBoolean("cupo_expulsado", true).apply()
    }

    /** false solo si el servidor confirma que este dispositivo ya no está entre los permitidos. */
    fun vigente(ctx: Context, negocio: String, idToken: String): Boolean {
        val p = ctx.getSharedPreferences("intis", Context.MODE_PRIVATE)
        val uid = p.getString("cupo_uid", "") ?: ""
        val yo = p.getString("cupo_dev", "") ?: ""
        val limite = p.getInt("cupo_limite", 1)
        if (uid.isEmpty() || yo.isEmpty() || negocio.isEmpty()) return true
        return try {
            val c = URL("$DOCS/negocios/$negocio/sesiones/${uid}_app").openConnection() as HttpURLConnection
            try {
                c.connectTimeout = 15_000
                c.readTimeout = 15_000
                c.setRequestProperty("Authorization", "Bearer $idToken")
                if (c.responseCode != 200) return true // sin registro (404) u otro error: no se expulsa
                val doc = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
                val valores = doc.optJSONObject("fields")?.optJSONObject("dispositivos")
                    ?.optJSONObject("arrayValue")?.optJSONArray("values")
                val lista = (0 until (valores?.length() ?: 0)).map { valores!!.getJSONObject(it).optString("stringValue") }
                lista.take(limite).contains(yo)
            } finally { c.disconnect() }
        } catch (_: Exception) { true }
    }

    /** Revisión completa con el refresh token del dueño (la usa el servicio que mantiene viva la app). */
    fun comprobarDueno(ctx: Context) {
        val p = ctx.getSharedPreferences("intis", Context.MODE_PRIVATE)
        val refresh = p.getString("token", "") ?: ""
        val negocio = p.getString("baseUrl", "") ?: ""
        if (refresh.isEmpty() || negocio.isEmpty() || expulsado(ctx)) return
        try {
            val c = URL("https://securetoken.googleapis.com/v1/token?key=$API_KEY").openConnection() as HttpURLConnection
            val idToken = try {
                c.requestMethod = "POST"
                c.connectTimeout = 15_000
                c.readTimeout = 15_000
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                c.outputStream.use { it.write(("grant_type=refresh_token&refresh_token=" + URLEncoder.encode(refresh, "UTF-8")).toByteArray()) }
                if (c.responseCode != 200) return
                JSONObject(c.inputStream.bufferedReader().use { it.readText() }).getString("id_token")
            } finally { c.disconnect() }
            if (!vigente(ctx, negocio, idToken)) revocar(ctx)
        } catch (_: Exception) { }
    }
}
