-- Host frame driver: a new LeafGreen game enters Route 1; the Fakemon mod
-- writes two creatures with the local text model and draws them with the
-- local image model; each is then shown in a wild battle screenshot.
-- POKEPORT_DRIVER=<this file> POKEPORT_SHOT_DIR=<dir> love .
local U = require("tests.drivers.util")
local DIR = os.getenv("POKEPORT_SHOT_DIR") or "/tmp/frlg_local_fakemon"
local fails = 0
local function result(ok, label) print((ok and "PASS " or "FAIL ") .. label); if not ok then fails = fails + 1 end; return ok end

return function(game)
  for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
  game:_handleBootAction({ action = "new_game", name = "RED" })
  U.wait(60)
  local Runtime = require("src.core.game3.runtime")
  local Map = require("src.core.game3.map")
  local Party = require("src.core.game3.party")
  local Battle = require("src.core.game3.battle")
  local BattleBridge = require("src.core.game3.battle_bridge")
  local Ui = require("src.core.game3.battle.ui")
  local session = Runtime.getSession()
  if not result(session ~= nil, "LeafGreen field session") then love.event.quit(1) return end
  local ok, err = pcall(function() Map.load(nil, game, "FR_ROUTE_1", { x = 10, y = 20, facing = "down" }) end)
  result(ok, "entered Route 1 " .. tostring(err or ""))

  -- Wait for the mod's two creatures (text + art) to reach the save directory.
  local function generated()
    local found = {}
    for _, name in ipairs(love.filesystem.getDirectoryItems("nvidia_fakemon") or {}) do
      local slot = name:match("^nvidia_(fake_%d+)_g3_%x+_front%.png$")
      if slot then found[slot] = true end
    end
    return found
  end
  local startedAt = love.timer.getTime()
  repeat
    U.wait(60)
    local g = generated()
  until (g.fake_001 and g.fake_002) or love.timer.getTime() - startedAt > 20 * 60
  local g = generated()
  if not result(g.fake_001 and g.fake_002,
      ("both creatures generated after %d s"):format(math.floor(love.timer.getTime() - startedAt))) then
    love.event.quit(1)
    return
  end

  -- Copy the generated battle pictures out for inspection.
  os.execute('mkdir -p "' .. DIR .. '"')
  for _, name in ipairs(love.filesystem.getDirectoryItems("nvidia_fakemon") or {}) do
    if name:match("_g3_") then
      local data = love.filesystem.read("nvidia_fakemon/" .. name)
      local f = data and io.open(DIR .. "/" .. name, "wb")
      if f then f:write(data); f:close() end
    end
  end
  session.party = {}
  local C = require("src.core.game3.constants").of("firered")
  Party.giveMon(session, C.species.byName.SPECIES_CHARMANDER, 30, "CHARMANDER")
  local function at_command() return Battle.isActive() and Ui._mode == "menu" end
  for slot = 1, 2 do
    local species = 412 + slot
    local started, err = BattleBridge.startWild(Runtime._mod, game, { species = species, level = 10 }, {})
    result(started, "wild battle with generated creature " .. slot .. (err and (": " .. tostring(err)) or ""))
    local last = 0
    for f = 1, 1500 do
      if at_command() then break end
      if Ui.dialogPending and Ui.dialogPending() and f - last >= 14 then last = f; U.tap(game, "a") else U.wait(1) end
    end
    U.wait(30)
    result(at_command() and U.still(game, ("%s/creature%d_battle.png"):format(DIR, slot)), "battle screenshot " .. slot)
    Battle.abort("run")
    for _ = 1, 600 do if not Battle.isActive() then break end U.wait(1) end
    U.wait(60)
  end
  print((fails == 0 and "PASS" or "FAIL") .. " frlg_local_fakemon failures=" .. fails)
  love.event.quit(fails == 0 and 0 or 1)
  U.wait(10)
end
