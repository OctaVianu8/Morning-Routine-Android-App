package com.octavianu.morning_glory

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ShieldTest {
    private val list = SiteList(sequenceOf("# comment", "", "listed.com", "bad.example.org", "not a site", "nodot"))
    private val rules = ShieldRules(on = true, keywords = listOf("zebra", "two words"), allowed = listOf("fine.listed.com"))

    private fun blocks(address: String, r: ShieldRules = rules) = r.blocks(address) { it in list }

    @Test
    fun listCoversSubdomainsOnly() {
        assertEquals(2, list.size)
        assertTrue(blocks("listed.com"))
        assertTrue(blocks("https://www.listed.com/page"))
        assertTrue(blocks("a.b.listed.com"))
        assertFalse(blocks("notlisted.com"))
        assertFalse(blocks("example.org"))
        assertFalse(blocks("com"))
    }

    @Test
    fun ownKeywordsMatchAnywhere() {
        assertTrue(blocks("zebra2.net"))
        assertTrue(blocks("google.com/search?q=big+ZEBRAS"))
        assertTrue(blocks("google.com/search?q=two%20words"))
        assertTrue(blocks("search two words")) // the bar can show the search itself
        assertFalse(blocks("google.com/search?q=100%&x=horse")) // bad escape
    }

    @Test
    fun builtInWordsMatchWholeWords() {
        assertTrue(blocks("google.com/search?q=xxx+videos"))
        assertFalse(blocks("maxxxed.com"))
    }

    @Test
    fun allowedAndOff() {
        assertFalse(blocks("fine.listed.com/zebra"))
        assertTrue(blocks("other.listed.com"))
        assertFalse(blocks("listed.com", rules.copy(on = false)))
    }

    @Test
    fun parse() {
        val r = ShieldRules.parse("""{"on":true,"keywords":[" Zebra ",""],"allowed":["a.com"],"blockBrowsers":false,"pending":null}""")
        assertEquals(ShieldRules(true, listOf("zebra"), listOf("a.com"), false), r)
        assertThrows(Exception::class.java) { ShieldRules.parse("""{"on":true}""") }
    }
}
