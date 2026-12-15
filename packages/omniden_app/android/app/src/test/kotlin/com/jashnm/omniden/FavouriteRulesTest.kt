package com.jashnm.omniden

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FavouriteRulesTest {
    private val reply = JSONObject(
        """
        {"ok": true, "source": "favourites", "tiles": [
          {"id": "desk_lamp", "name": "Desk lamp", "room": "Study", "kind": "light",
           "online": true, "on": true, "words": "On, 60%", "canToggle": true, "needsUnlock": false},
          {"id": "front_door", "name": "Front door", "kind": "lock",
           "online": true, "on": false, "words": "Off", "canToggle": true, "needsUnlock": true},
          {"id": "hall_lamp", "name": "Hall lamp", "room": null, "kind": "light",
           "online": false, "words": "Not answering", "canToggle": false, "needsUnlock": false}
        ]}
        """,
    )

    private val tiles = FavouriteTile.listOf(reply)!!

    @Test
    fun readsEveryTileInOrder() {
        assertEquals(listOf("desk_lamp", "front_door", "hall_lamp"), tiles.map { it.id })
        assertEquals("Study", tiles[0].room)
        assertNull("a null room is no room", tiles[2].room)
        assertNull("a state nobody read is not off", tiles[2].on)
        assertEquals(tiles[0], FavouriteTile.fromJson(tiles[0].toJson()))
    }

    @Test
    fun aFailedReplyIsNoTiles() {
        assertNull(FavouriteTile.listOf(EngineSocketStub.failure()))
        assertNull(FavouriteTile.fromJson(JSONObject().put("name", "No id")))
    }

    @Test
    fun aLockAsksToUnlockAndALostDeviceOpens() {
        assertEquals(TapAction.TOGGLE, FavouriteRules.tapAction(tiles[0]))
        assertEquals(TapAction.UNLOCK_THEN_TOGGLE, FavouriteRules.tapAction(tiles[1]))
        assertEquals(TapAction.OPEN, FavouriteRules.tapAction(tiles[2]))
    }

    @Test
    fun aSwitchSendsTheOtherWayAndUnlockedOnlyAfterTheUnlock() {
        val lamp = FavouriteRules.toggleArgs(tiles[0], unlocked = false)
        assertEquals(false, lamp.getBoolean("on"))
        assertFalse(lamp.has("unlocked"))
        val door = FavouriteRules.toggleArgs(tiles[1], unlocked = true)
        assertEquals(true, door.getBoolean("on"))
        assertTrue(door.getBoolean("unlocked"))
        assertEquals(true, FavouriteRules.toggleArgs(tiles[0], unlocked = false, on = true).getBoolean("on"))
    }

    @Test
    fun theLineSaysSendingThenTheWords() {
        assertEquals("Sending", FavouriteRules.stateLine(tiles[0], FavouriteRules.SENDING))
        assertEquals("On, 60%", FavouriteRules.stateLine(tiles[0], null))
        assertEquals("On, 60%", FavouriteRules.stateLine(tiles[0], " "))
    }

    @Test
    fun aRowReadsWithNoRoleWordAndNoEmptySlot() {
        val lamp = FavouriteRules.description(tiles[0], null)
        assertEquals("Desk lamp, Study, On, 60%, tap to turn off", lamp)
        val hall = FavouriteRules.description(tiles[2], null)
        assertEquals("Hall lamp, Not answering, opens it", hall)
        for (d in tiles.map { FavouriteRules.description(it, null) }) {
            assertFalse(d, d.contains("null") || d.contains(", ,") || d.contains("Button"))
        }
    }

    @Test
    fun aWidgetFollowsHomeUnlessItHasItsOwnList() {
        assertFalse(FavouriteRules.tilesArgs(null).has("ids"))
        assertEquals("[\"a\",\"b\"]", FavouriteRules.tilesArgs(listOf("a", "b")).getJSONArray("ids").toString())
    }
}

/** A failed engine reply, shaped as EngineSocket.failure makes it. */
private object EngineSocketStub {
    fun failure(): JSONObject = JSONObject()
        .put("ok", false)
        .put("error", JSONObject().put("type", "unreachable").put("message", "not running"))
}
