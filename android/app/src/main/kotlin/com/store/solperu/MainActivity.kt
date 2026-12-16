package com.store.solperu

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val prefs = getSharedPreferences("intis", MODE_PRIVATE)
        MethodChannel(engine.dartExecutor.binaryMessenger, "solperu/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isListenerEnabled" -> {
                        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
                        val on = flat.split(":").any { ComponentName.unflattenFromString(it)?.packageName == packageName }
                        if (on) rebind()
                        result.success(on)
                    }
                    "consumeGoHome" -> { result.success(goHome); goHome = false }
                    "testVoice" -> {
                        val sample = org.json.JSONObject().put("issuer", "SolPerú").put("wallet", "Yape").put("amount", 2.0)
                        val ok = try { Announcer.speak(this, Announcer.phrase(sample)) } catch (e: Exception) { false }
                        result.success(ok)
                    }
                    "setCupo" -> {
                        val m = call.arguments as Map<*, *>
                        val e = prefs.edit()
                            .putString("cupo_uid", m["uid"] as String)
                            .putString("cupo_dev", m["dispositivo"] as String)
                            .putInt("cupo_limite", m["limite"] as Int)
                        if (m["reiniciar"] == true) e.putBoolean("cupo_expulsado", false) // inicio o cierre de sesión
                        e.apply()
                        result.success(null)
                    }
                    "setCaja" -> {
                        val m = call.arguments as Map<*, *>
                        val token = m["token"] as String
                        val negocio = m["negocio"] as String
                        val cambio = negocio != prefs.getString("caja_negocio", "") ||
                            token.isEmpty() != prefs.getString("caja_token", "").isNullOrEmpty()
                        val e = prefs.edit().putString("caja_token", token).putString("caja_negocio", negocio)
                        if (cambio) e.remove("caja_ultima")
                        e.apply()
                        if (!Cupo.expulsado(this)) CajeroService.sync(this)
                        result.success(null)
                    }
                    "keepScreenOn" -> {
                        val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }
                    "hasOverlayPermission" -> result.success(Settings.canDrawOverlays(this))
                    "openOverlaySettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:$packageName")))
                        } catch (e: Exception) { openAppDetails() }
                        result.success(null)
                    }
                    "isBatteryIgnored" -> {
                        val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "requestBatteryExemption" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, android.net.Uri.parse("package:$packageName")))
                        } catch (e: Exception) {
                            try { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) } catch (e2: Exception) { openAppDetails() }
                        }
                        result.success(null)
                    }
                    "isAutostartAllowed" -> result.success(autostartAllowed())
                    "openAutostart" -> {
                        try {
                            startActivity(Intent().setComponent(ComponentName("com.miui.securitycenter",
                                "com.miui.permcenter.autostart.AutoStartManagementActivity")))
                        } catch (e: Exception) { openAppDetails() }
                        result.success(null)
                    }
                    "requestNotifPermission" -> {
                        if (android.os.Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            pendingNotif = result
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7001)
                        } else result.success(true)
                    }
                    "getFlag" -> result.success(prefs.getBoolean("flag_" + call.arguments.toString(), false))
                    "setFlag" -> {
                        val m = call.arguments as Map<*, *>
                        prefs.edit().putBoolean("flag_" + m["key"], m["value"] as Boolean).apply()
                        result.success(null)
                    }
                    "openListenerSettings" -> {
                        openListenerSettings()
                        result.success(null)
                    }
                    "getInstalledApps" -> Thread {
                        try {
                            val pm = packageManager
                            val main = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                            val list = pm.queryIntentActivities(main, 0)
                                .mapNotNull {
                                    try { it.activityInfo.packageName to it.loadLabel(pm).toString() }
                                    catch (e: Exception) { null }
                                }
                                .filter { it.first != packageName }
                                .distinctBy { it.first }
                                .sortedBy { it.second.lowercase() }
                                .map { mapOf("name" to it.second, "package" to it.first, "icon" to icon(pm, it.first)) }
                            runOnUiThread { result.success(list) }
                        } catch (e: Throwable) {
                            runOnUiThread { result.error("APPS_ERROR", e.message, null) }
                        }
                    }.start()
                    "statusBarHeight" -> {
                        val id = resources.getIdentifier("status_bar_height", "dimen", "android")
                        result.success(if (id > 0) resources.getDimensionPixelSize(id) else 0)
                    }
                    "getMonitored" -> result.success((prefs.getStringSet("monitored", emptySet()) ?: emptySet()).toList())
                    "setMonitored" -> {
                        prefs.edit().putStringSet("monitored", (call.arguments as List<*>).map { it.toString() }.toSet()).apply()
                        result.success(null)
                    }
                    "setAuth" -> {
                        val m = call.arguments as Map<*, *>
                        prefs.edit().putString("token", m["token"] as String).putString("baseUrl", m["baseUrl"] as String).apply()
                        result.success(null)
                    }
                    "getHistory" -> result.success(PaymentListenerService.readHistory(this))
                    "clearHistory" -> {
                        prefs.edit().remove("history").apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Xiaomi/MIUI: lee el permiso "Inicio automático" (op 10008). En otras marcas, o si falla, se toma la excepción de batería. */
    private fun autostartAllowed(): Boolean {
        val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
        val bateria = pm.isIgnoringBatteryOptimizations(packageName)
        val fab = android.os.Build.MANUFACTURER.lowercase()
        if (!(fab.contains("xiaomi") || fab.contains("redmi") || fab.contains("poco"))) return bateria
        return try {
            val ops = getSystemService(APP_OPS_SERVICE) as android.app.AppOpsManager
            val m = android.app.AppOpsManager::class.java.getMethod("checkOpNoThrow",
                Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, String::class.java)
            (m.invoke(ops, 10008, android.os.Process.myUid(), packageName) as Int) == android.app.AppOpsManager.MODE_ALLOWED
        } catch (_: Exception) { bateria }
    }

    private var pendingNotif: MethodChannel.Result? = null
    private var goHome = false

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.getBooleanExtra("go_home", false) == true) goHome = true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("go_home", false)) goHome = true
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7001) {
            pendingNotif?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingNotif = null
        }
    }

    override fun onResume() {
        super.onResume()
        KeepAliveService.appVisible = true
        getSharedPreferences("intis", MODE_PRIVATE).edit().putBoolean("bar_off", false).apply()
        rebind()
        startKeepAlive()
    }

    override fun onPause() {
        KeepAliveService.appVisible = false
        super.onPause()
    }

    private fun listenerOn(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
        return flat.split(":").any { ComponentName.unflattenFromString(it)?.packageName == packageName }
    }

    /** Inicia el servicio en primer plano (barra fija + barrita flotante) si el permiso de lectura está activo. */
    private fun startKeepAlive() {
        try { if (listenerOn()) KeepAliveService.start(this) } catch (e: Exception) { }
    }

    private fun openAppDetails() {
        try {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(android.net.Uri.parse("package:$packageName")))
        } catch (e: Exception) { }
    }

    /** Pide a Android reconectar el servicio de notificaciones si el sistema lo había desconectado. */
    private fun rebind() {
        try {
            NotificationListenerService.requestRebind(ComponentName(this, PaymentListenerService::class.java))
        } catch (e: Exception) { }
    }

    /** Abre directo "Permitir acceso a las notificaciones" de esta app (Android 11+); si falla, abre la lista general. */
    private fun openListenerSettings() {
        try {
            val cn = ComponentName(this, PaymentListenerService::class.java).flattenToString()
            startActivity(
                Intent("android.settings.NOTIFICATION_LISTENER_DETAIL_SETTINGS")
                    .putExtra("android.provider.extra.NOTIFICATION_LISTENER_COMPONENT_NAME", cn)
            )
        } catch (e: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            } catch (e2: Exception) {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                        .setData(android.net.Uri.parse("package:$packageName"))
                )
            }
        }
    }

    private fun icon(pm: PackageManager, pkg: String): String? = try {
        val d = pm.getApplicationIcon(pkg)
        val bmp = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, 96, 96); d.draw(Canvas(bmp))
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 90, out)
        Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    } catch (e: Exception) { null }
}
