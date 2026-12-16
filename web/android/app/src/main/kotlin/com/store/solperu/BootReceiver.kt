package com.store.solperu

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.provider.Settings

/** Al encender el teléfono (o actualizar la app) vuelve a iniciar el servicio en primer plano. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        CajeroService.sync(ctx)
        try {
            val flat = Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners") ?: ""
            val on = flat.split(":").any { ComponentName.unflattenFromString(it)?.packageName == ctx.packageName }
            if (on) KeepAliveService.start(ctx)
        } catch (_: Exception) { }
    }
}
