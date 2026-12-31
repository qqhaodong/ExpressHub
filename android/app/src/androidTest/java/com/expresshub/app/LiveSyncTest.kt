package com.expresshub.app

import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.expresshub.app.auth.*
import com.expresshub.app.data.*
import android.net.ConnectivityManager
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeout
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import java.io.File

/** Opt in on a dedicated QA device. Input is copied to app-private storage via stdin, never built into the app. */
@RunWith(AndroidJUnit4::class)
class LiveSyncTest {
    @Test fun exchange() {
        val step = InstrumentationRegistry.getArguments().getString("exchange")
        Assume.assumeTrue(step in listOf("start","offlineStart","verifyUndo","verifyArchive","recoverCursor","tailEdit","tailVerify","clear"))
        val app=ApplicationProvider.getApplicationContext<ExpressApp>()
        val claim=File(app.filesDir,"exchange")
        val (owner,api,endpoint) = try { claim.readLines().take(3) } finally { claim.delete() }
        require(owner.matches(Regex("lab-[0-9a-f]{24}")))
        val c=Connection.parse(endpoint,owner)
        val previous=app.vault.config()
        val originalKey=app.vault.api(c)
        val no = "EH" + owner.takeLast(12).uppercase()
        val offline = step == "offlineStart"
        val ready = File(app.filesDir, "reconnect-ready")
        val connectivity = app.getSystemService(ConnectivityManager::class.java)
        if (offline) require(originalKey.isEmpty() && app.vault.api(previous).isEmpty() && !ready.exists())
        runBlocking {
            try {
                val identity = app.vault.device
                if (offline) {
                    withTimeout(15_000) { while (connectivity.activeNetwork != null) delay(200) }
                    app.connection.value = c
                } else Remote(c,identity,api,false).test()
                app.vault.configure(c,api)
                val sync = app.sync
                val db = app.db
                if (step == "start" || offline) {
                    val queued = db.edit(c.scope) {
                        manual(Manual(no, title="隔离联调", atStation=true, code="QA-0818", location="移动端联调", phone="0079", source="xiaohongshu"))
                    }
                    assertTrue(db.snapshot(c.scope).queued>=2)
                    if (offline) {
                        assertNull(connectivity.activeNetwork)
                        assertTrue(ready.createNewFile())
                        // No call to sync or requestSync until production network callbacks have drained the queue.
                        withTimeout(80_000) {
                            while (db.snapshot(c.scope).queued > 0 || !app.syncStatus.value.startsWith("已同步")) delay(250)
                        }
                        assertNotNull(connectivity.activeNetwork)
                    } else sync.sync(c)
                    assertEquals(0,db.snapshot(c.scope).queued)
                    db.edit(c.scope) { pick(queued.client_pkg_id) }
                    sync.sync(c)
                    sync.sync(c)
                    assertEquals(1,db.snapshot(c.scope).select("picked").size)
                    assertEquals(0,db.snapshot(c.scope).queued)
                } else {
                    if (step == "recoverCursor") db.edit(c.scope) { local("cursor","invalid-test-cursor") }
                    sync.sync(c)
                    val state = db.snapshot(c.scope)
                    val parcel = state.visible().single { it.tracking_no==no }
                    assertEquals("xiaohongshu",parcel.sourceId)
                    assertEquals("manual",parcel.source_type)
                    when (step) {
                        "verifyUndo" -> {
                            assertEquals("pending",parcel.status_category)
                            assertEquals(1,state.pickups[parcel.client_pkg_id]?.deleted)
                        }
                        "verifyArchive" -> {
                            assertEquals("picked",parcel.status_category)
                            assertEquals("manual",state.archive(parcel.client_pkg_id)?.picked_source)
                        }
                        "recoverCursor" -> {
                            assertNotEquals("invalid-test-cursor",state.local["cursor"])
                            assertEquals("picked",parcel.status_category)
                        }
                        "tailEdit" -> {
                            db.edit(c.scope) { save(state.phones.getValue("0079").copy(
                                source="manual", remark="联调", hidden=1, updated_at=now())) }
                            sync.sync(c)
                            assertEquals(0,db.snapshot(c.scope).queued)
                        }
                        "tailVerify" -> {
                            val tail = state.phones.getValue("0079")
                            assertEquals("回归",tail.remark)
                            assertEquals(0,tail.hidden)
                            assertEquals("picked",parcel.status_category)
                        }
                        "clear" -> {
                            db.edit(c.scope) { clearArchive() }
                            sync.sync(c)
                            assertEquals(0,db.snapshot(c.scope).select("picked").size)
                        }
                    }
                }
            } finally {
                if (offline) {
                    app.connection.value = previous
                    ready.delete()
                }
                app.vault.configure(c,originalKey)
                app.vault.configure(previous,null)
            }
        }
    }
}
