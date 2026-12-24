package com.octavianu.morning_glory

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

class DontTest {
    private fun dont(id: String, pkg: String, endsAt: Long, site: String = "$id.com") =
        """{"id":"$id","packages":["$pkg"],"sites":["$site"],"endsAt":$endsAt}"""

    private fun list(vararg d: String) = JSONArray(d.joinToString(",", "[", "]"))
    private fun parse(a: JSONArray) = (0 until a.length()).map { Dont.parse(a.getJSONObject(it)) }

    @Test
    fun findsAppsAndSitesUntilTheTimeIsUp() {
        val donts = parse(list(dont("x", "insta", 1000)))
        assertEquals("x", Dont.find(donts, Target("insta"), 999)?.limit?.id)
        assertEquals("x", Dont.find(donts, Target("chrome", "x.com"), 0)?.limit?.id)
        assertNull(Dont.find(donts, Target("insta"), 1000))
        assertNull(Dont.find(donts, Target("maps"), 0))
        assertNull(Dont.find(donts, Target("chrome", "other.com"), 0))
    }

    @Test
    fun aNewOneJoinsWhatIsRunningAndReplacesItself() {
        val old = list(dont("a", "one", 100), dont("b", "two", 900), dont("c", "three", 900))
        val all = parse(Dont.merge(old, list(dont("c", "four", 950)), 500))
        assertEquals(listOf("b", "c"), all.map { it.limit.id })
        assertEquals(setOf("four"), all.last().limit.packages)
    }

    @Test
    fun somethingUnreadableIsRefused() {
        assertThrows(Exception::class.java) { Dont.merge(JSONArray(), JSONArray("""[{"id":"a"}]"""), 0) }
    }
}
