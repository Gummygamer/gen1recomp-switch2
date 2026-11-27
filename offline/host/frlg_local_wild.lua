-- Host frame driver: a new LeafGreen game walks onto Route 1 and rolls the
-- engine's own wild encounters there (Encounters.onStep, the path grass
-- steps take). Before any creature exists they are vanilla; once the Fakemon
-- mod has written its first creature (local text + image models), every wild
-- encounter on Route 1 is a Fakemon, and one is fought to a screenshot.
-- POKEPORT_DRIVER=<this file> POKEPORT_SHOT_DIR=<dir> love .
local U = require("tests.drivers.util")
local DIR = os.getenv("POKEPORT_SHOT_DIR") or "/tmp/frlg_local_wild"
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
  local Encounters = require("src.core.game3.encounters")
  local Ui = require("src.core.game3.battle.ui")
  local session = Runtime.getSession()
  if not result(session ~= nil, "LeafGreen field session") then love.event.quit(1) return end
  Map.load(nil, game, "FR_ROUTE_1", { x = 10, y = 20, facing = "down" })
  U.wait(60)

  -- Grass cells of Route 1, as the engine classifies them.
  local grass = {}
  for y = 0, 80 do for x = 0, 40 do
    if Encounters.terrainAt(x, y) == "land" then grass[#grass + 1] = { x, y } end
  end end
  if not result(#grass > 0, ("Route 1 grass cells: %d"):format(#grass)) then love.event.quit(1) return end
  local function roll(n)
    local out = {}
    for i = 1, n do
      local cell = grass[(i % #grass) + 1]
      Encounters.resetRateModifiers()
      local enc = Encounters.onStep("FR_ROUTE_1", "land", { x = cell[1], y = cell[2], enterFromOther = true })
      if enc then out[#out + 1] = enc end
    end
    return out
  end
  local function speciesOf(enc) return tonumber(enc.species) or tonumber(enc.speciesId) or -1 end

  local before = roll(3000)
  local vanilla = #before > 0
  for _, enc in ipairs(before) do vanilla = vanilla and speciesOf(enc) <= 411 end
  result(vanilla, ("before generation: %d wild encounters, all vanilla"):format(#before))

  -- Wait for the first creature (text + art) for this map.
  local function generated()
    for _, name in ipairs(love.filesystem.getDirectoryItems("nvidia_fakemon") or {}) do
      if name:match("^nvidia_fake_%d+_g3_%x+_front%.png$") then return true end
    end
    return false
  end
  local startedAt = love.timer.getTime()
  repeat U.wait(60) until generated() or love.timer.getTime() - startedAt > 20 * 60
  U.wait(120)
  if not result(generated(), ("first creature after %d s"):format(math.floor(love.timer.getTime() - startedAt))) then
    love.event.quit(1)
    return
  end

  local after = roll(3000)
  local allFakemon = #after > 0
  for _, enc in ipairs(after) do allFakemon = allFakemon and speciesOf(enc) >= 413 end
  result(allFakemon, ("after generation: %d wild encounters, all Fakemon (first species %s)")
    :format(#after, tostring(after[1] and speciesOf(after[1]))))

  -- Fight one of them through the normal wild battle path.
  os.execute('mkdir -p "' .. DIR .. '"')
  session.party = {}
  local C = require("src.core.game3.constants").of("firered")
  Party.giveMon(session, C.species.byName.SPECIES_CHARMANDER, 30, "CHARMANDER")
  local enc = after[1]
  local started, err = BattleBridge.startWild(Runtime._mod, game, { species = speciesOf(enc), level = enc.level or 3 }, {})
  result(started, "wild battle with a Route 1 encounter" .. (err and (": " .. tostring(err)) or ""))
  local last = 0
  for f = 1, 1500 do
    if Battle.isActive() and Ui._mode == "menu" then break end
    if Ui.dialogPending and Ui.dialogPending() and f - last >= 14 then last = f; U.tap(game, "a") else U.wait(1) end
  end
  U.wait(30)
  result(U.still(game, DIR .. "/route1_wild.png"), "battle screenshot")
  Battle.abort("run")
  print((fails == 0 and "PASS" or "FAIL") .. " frlg_local_wild failures=" .. fails)
  love.event.quit(fails == 0 and 0 or 1)
  U.wait(10)
end
