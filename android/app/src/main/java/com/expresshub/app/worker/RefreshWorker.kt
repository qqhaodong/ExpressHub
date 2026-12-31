package com.expresshub.app.worker

import android.content.Context
import androidx.work.*
import com.expresshub.app.ExpressApp
import com.expresshub.app.data.Hub
import java.util.concurrent.TimeUnit

class RefreshWorker(ctx: Context, parameters: WorkerParameters) : CoroutineWorker(ctx, parameters) {
    override suspend fun doWork(): Result {
        val app = applicationContext as ExpressApp
        val c = app.connection.value
        val hub = app.db.snapshot(c.scope)
        if (!hub.on("bg_refresh_enabled", false) || hub.on("wifi_only", false) && !app.wifi()) return Result.success()
        app.refreshChannels(c, "bg")
        app.synchronize(c)
        return Result.success()
    }
    companion object {
        fun schedule(context: Context, hub: Hub) {
            val work = WorkManager.getInstance(context)
            if (!hub.on("bg_refresh_enabled", false)) { work.cancelUniqueWork("refresh"); return }
            val network = if (hub.on("wifi_only", false)) NetworkType.UNMETERED else NetworkType.CONNECTED
            val request = PeriodicWorkRequestBuilder<RefreshWorker>(30, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(network).build()).build()
            work.enqueueUniquePeriodicWork("refresh", ExistingPeriodicWorkPolicy.UPDATE, request)
        }
    }
}
