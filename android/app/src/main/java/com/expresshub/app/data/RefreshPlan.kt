package com.expresshub.app.data

import android.os.SystemClock
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit

/** Start the first account of each channel before the second. The time
 * budget also covers queuing behind other connections or a rendered read. */
internal suspend fun scheduleRefresh(
    accounts: List<Account>,
    clock: () -> Long = { SystemClock.elapsedRealtime() },
    run: suspend (Account, Long) -> Unit,
) {
    val lanes = accounts.groupBy { it.channel }
    val order = (0 until (lanes.values.maxOfOrNull { it.size } ?: 0)).flatMap { index ->
        lanes.values.mapNotNull { it.getOrNull(index) }
    }
    val permits = Semaphore(6)
    val locks = lanes.mapValues { Mutex() }
    val nextByChannel = java.util.concurrent.ConcurrentHashMap<String, Long>()
    val deadline = clock() + 18_000L
    supervisorScope {
        order.map { a ->
            async {
                permits.withPermit {
                    locks.getValue(a.channel).withLock {
                        val next = nextByChannel[a.channel] ?: clock()
                        delay(minOf(deadline, next) - clock())
                        nextByChannel[a.channel] = clock() + 450L
                    }
                    run(a, (deadline - clock()).coerceIn(0L, 15_000L))
                }
            }
        }.awaitAll()
    }
}
