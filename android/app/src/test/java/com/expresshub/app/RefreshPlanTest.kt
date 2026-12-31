package com.expresshub.app

import com.expresshub.app.data.*
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.*
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RefreshPlanTest {
    private val accounts = bindableChannels.flatMap { channel ->
        (1..3).map { Account("$channel-$it", channel) }
    }

    @Test fun staggerNineAccountsWithoutBlockingOtherChannels() = runTest {
        val starts = mutableMapOf<String, Long>()
        var active = 0
        var maximum = 0
        scheduleRefresh(accounts,{ currentTime }) { a, budget ->
            val elapsed = currentTime
            val prior = starts.put(a.channel, elapsed)
            if (prior == null) assertEquals(0L, elapsed)
            else assertTrue(elapsed - prior >= 450L)
            maximum = maxOf(maximum, ++active)
            assertEquals(15_000L,budget)
            delay(900)
            active--
        }
        assertEquals(6,maximum)
        assertEquals(3,starts.size)
        assertTrue(currentTime < 4000L)
    }

    @Test fun stalledCallsStayWithinBatchBudgetAndReturnAllOutcomes() = runTest {
        val seen = mutableSetOf<String>()
        val budgets = mutableListOf<Long>()
        scheduleRefresh(accounts,{ currentTime }) { a, budget ->
            seen += a.client_account_id
            budgets += budget
            delay(budget)
        }
        assertEquals(9,seen.size)
        assertTrue(budgets.all { it in 0..15_000L })
        assertTrue(budgets.any { it in 1..3_000L })
        assertEquals(18_000L,currentTime)
    }
}
