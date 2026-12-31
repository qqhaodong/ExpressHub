package com.expresshub.app

import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.expresshub.app.auth.*
import kotlinx.coroutines.*
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith

/** Explicitly opt into a public entry-point test. Never log a page body,
 * query string or cookie. This does not assert a successful channel sync. */
@RunWith(AndroidJUnit4::class)
class OfficialEntryTest {
    @Test fun publicEntry() {
        val args = InstrumentationRegistry.getArguments()
        val channel = args.getString("official")
        Assume.assumeTrue(channel in setOf("taobao","jd","pdd"))
        val app = ApplicationProvider.getApplicationContext<ExpressApp>()
        val site = app.channelClient.sites.getValue(requireNotNull(channel))
        val url = if (args.getString("entry") == "alternate") site.alternative else site.orders
        runBlocking {
            withTimeout(35_000L) {
                WebSessions.withPage(app,site) { page ->
                    page.load(url)
                    do {
                        delay(250)
                        if (page.finished) delay(2_000)
                    } while (!page.finished && page.failure == null)
                    assertNull(page.failure, page.failure)
                    val endpoint = page.view.url.orEmpty()
                    assertTrue(site.allowed(endpoint))
                    val origin = site.origin(endpoint)
                    val status = InstrumentationRegistry.getInstrumentation()
                    status.sendStatus(1,android.os.Bundle().apply {
                        putString("stream","official domain $origin, unauthenticated, no data read\n")
                    })
                }
            }
        }
    }
}
