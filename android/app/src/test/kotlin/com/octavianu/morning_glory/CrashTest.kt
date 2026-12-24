package com.octavianu.morning_glory

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class CrashTest {
    @Test
    fun `a report has the type and the place, never the message`() {
        val e = IllegalStateException("limit secret.com", RuntimeException("habit Secret"))
        val clean = withoutMessage(e)
        assertFalse(clean.stackTraceToString().contains("secret", ignoreCase = true))
        assertEquals("java.lang.IllegalStateException", clean.message)
        assertEquals("java.lang.RuntimeException", clean.cause!!.message)
        assertArrayEquals(e.stackTrace, clean.stackTrace)
    }

    @Test
    fun `errors that cause each other end`() {
        val a = RuntimeException("a")
        val b = RuntimeException("b", a)
        a.initCause(b)
        withoutMessage(a)
    }
}
