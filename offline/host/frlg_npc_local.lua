-- Host frame driver: the NPC chat mod's own worker thread answers a LeafGreen
-- NPC question; prints which route the mod chose and the reply.
local U = require("tests.drivers.util")
return function(game)
  for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
  game:_handleBootAction({ action = "new_game", name = "RED" })
  U.wait(60)
  local Client = require("mods.nim_npc_chat.nim_client")
  local route = require("mods.nim_npc_chat.text_route").route(
    require("mods.nim_npc_chat.local_llm").available(), Client.hasApiKey() and true or false)
  print("NPC route: " .. route)
  local request = Client.buildRequest({ gameName = "Pokemon LeafGreen", mapId = "FR_PALLET_TOWN",
    vanillaText = "Technology is incredible! You can now store and recall items and POKEMON as data via PC!" },
    "What should I do before leaving town?", {})
  local channel = love.thread.getChannel("npc_local_test")
  local thread = love.thread.newThread("mods/nim_npc_chat/nim_worker.lua")
  thread:start("npc_local_test", request, "npc_local_test")
  local envelope
  for _ = 1, 60 * 300 do envelope = channel:pop(); if envelope then break end U.wait(1) end
  local body, err = Client.decodeEnvelope(envelope or "")
  local reply = body and Client.parseCompletion(body)
  print((reply and "PASS" or "FAIL") .. " NPC reply via " .. route .. ": " .. tostring(reply or err))
  love.event.quit(reply and 0 or 1)
  U.wait(10)
end
