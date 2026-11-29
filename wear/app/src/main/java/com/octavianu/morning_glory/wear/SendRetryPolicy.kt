package com.octavianu.morning_glory.wear

/** Pure timing rules for re-sending the wake signal when the phone is unreachable. */
object SendRetryPolicy {
    const val RETRY_EVERY_MS = 20_000L
    const val GIVE_UP_BEFORE_ALARM_MS = 60_000L
    const val ATTEMPTS_PER_BATCH = 3
    const val ATTEMPT_GAP_MS = 4_000L

    /** Last moment (exclusive) at which a new batch may start. */
    fun deadline(alarmTimeMillis: Long): Long = alarmTimeMillis - GIVE_UP_BEFORE_ALARM_MS

    /** When the next batch should start, given when the previous one started. */
    fun nextBatchAt(lastBatchStartedAt: Long): Long = lastBatchStartedAt + RETRY_EVERY_MS

    /** True when no further batch should be started at [nextAt]. */
    fun shouldGiveUp(nextAt: Long, alarmTimeMillis: Long): Boolean = nextAt >= deadline(alarmTimeMillis)
}
