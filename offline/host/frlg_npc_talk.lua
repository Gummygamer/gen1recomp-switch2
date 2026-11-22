-- Host frame driver: a real NPC conversation in LeafGreen. The player walks
-- up to a Pallet Town resident, presses A, types a question on the NPC chat
-- mod's overlay and submits it; the reply appears in the game's message box.
-- POKEPORT_DRIVER=<this file> POKEPORT_SHOT_DIR=<dir> love .
local U = require("tests.drivers.util")
local DIR = os.getenv("POKEPORT_SHOT_DIR") or "/tmp/frlg_npc_talk"
local fails = 0
local function result(ok, label) print((ok and "PASS " or "FAIL ") .. label); if not ok then fails = fails + 1 end; return ok end

return function(game)
  for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
  game:_handleBootAction({ action = "new_game", name = "RED" })
  U.wait(60)
  local Map = require("src.core.game3.map")
  local Objects = require("src.core.game3.objects")
  local Message = require("src.ui.game3.message")
  local Gen3Chat = require("mods.nim_npc_chat.gen3_chat")
  local shown
  local show = Message.show
  Message.show = function(text, opts) shown = text; return show(text, opts) end

  Map.load(nil, game, "FR_PALLET_TOWN", { x = 10, y = 10, facing = "down" })
  U.wait(60)
  -- A resident whose script is plain small talk (what the mod takes over).
  local target
  for _, lid in ipairs(Objects.listActive()) do
    local eo = Objects._byId[lid]
    if eo and Gen3Chat.classify(eo) then target = eo break end
  end
  if not result(target ~= nil, "found a small-talk NPC in Pallet Town") then love.event.quit(1) return end
  print(("NPC %s at %d,%d"):format(tostring(target.localId), target.cellX, target.cellY))
  -- Stand below the NPC, facing up, and talk.
  Map.load(nil, game, "FR_PALLET_TOWN", { x = target.cellX, y = target.cellY + 1, facing = "up" })
  U.wait(60)
  U.tap(game, "a")
  U.wait(30)
  for c in ("what should i do before leaving town"):gmatch(".") do
    love.keypressed(c == " " and "space" or c, c == " " and "space" or c, false)
    U.wait(2)
  end
  U.wait(10)
  result(U.shot(game, DIR .. "/npc_1_typing.png"), "typing overlay captured")
  love.keypressed("return", "return", false)
  U.wait(20)
  result(U.shot(game, DIR .. "/npc_2_waiting.png"), "waiting screen captured")
  for _ = 1, 60 * 240 do if shown then break end U.wait(1) end
  result(shown ~= nil, "NPC answered in the message box: " .. tostring(shown))
  U.wait(240) -- let the box print its text
  result(U.shot(game, DIR .. "/npc_3_reply.png"), "reply captured")
  print((fails == 0 and "PASS" or "FAIL") .. " frlg_npc_talk failures=" .. fails)
  love.event.quit(fails == 0 and 0 or 1)
  U.wait(10)
end
