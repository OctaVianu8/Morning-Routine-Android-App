package com.octavianu.morning_glory.wear

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SendRetryPolicyTest {
    private val alarm = 10_000_000L

    @Test fun nextBatchIsTwentySecondsAfterLastStart() {
        assertEquals(1_020_000L, SendRetryPolicy.nextBatchAt(1_000_000L))
    }

    @Test fun deadlineIsSixtySecondsBeforeAlarm() {
        assertEquals(alarm - 60_000L, SendRetryPolicy.deadline(alarm))
    }

    @Test fun retriesWhileBeforeDeadline() {
        assertFalse(SendRetryPolicy.shouldGiveUp(alarm - 60_001L, alarm))
        assertFalse(SendRetryPolicy.shouldGiveUp(alarm - 5 * 60_000L, alarm))
    }

    @Test fun givesUpAtOrAfterDeadline() {
        assertTrue(SendRetryPolicy.shouldGiveUp(alarm - 60_000L, alarm))
        assertTrue(SendRetryPolicy.shouldGiveUp(alarm, alarm))
        assertTrue(SendRetryPolicy.shouldGiveUp(alarm + 1, alarm))
    }

    @Test fun decisionJustBeforeDeadlineGivesUpAfterFirstBatch() {
        val start = alarm - 70_000L
        assertTrue(SendRetryPolicy.shouldGiveUp(SendRetryPolicy.nextBatchAt(start), alarm))
    }
}
