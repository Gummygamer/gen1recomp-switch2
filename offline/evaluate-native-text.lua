-- Host end-to-end check of the native text bridge (same C++ as the console)
-- through the mods' adapters. From game/:
--   NS2TEXT_MODEL=<dory.gguf> NS2_GBA_CACHE=<cache> LUA_CPATH=<dir>/?.so \
--   luajit ../offline/evaluate-native-text.lua
package.path = "./?.lua;./?/init.lua;" .. package.path
local Json = require("src.link.Json")
local Client = require("mods.nvidia_fakemon.fakemon_client")
local LocalLlm = require("mods.nvidia_fakemon.local_llm")
local Npc = require("mods.nim_npc_chat.nim_client")
assert(LocalLlm.available(), "ns2text model not found")
-- LeafGreen catalog rebuilt from the ROM import, as evaluate-llm.lua does.
local root = assert(os.getenv("NS2_GBA_CACHE")) .. "/pokemon/"
local function idOf(n) local s = tostring(n):upper():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""); return s:match("^[A-Z][A-Z0-9_]*$") and s or "" end
local names, moveNames, battle = dofile(root .. "names.lua"), dofile(root .. "move_names.lua"), dofile(root .. "battle_moves.lua").moves
local TYPES = { [0] = "NORMAL", "FIGHTING", "FLYING", "POISON", "GROUND", "ROCK", "BUG", "GHOST", "STEEL", "MYSTERY",
  "FIRE", "WATER", "GRASS", "ELECTRIC", "PSYCHIC", "ICE", "DRAGON", "DARK" }
local gen3 = { species = {}, moves = {}, moveTypes = {} }
for i = 1, 411 do gen3.species[i] = names[i] and idOf(names[i]) or "" end
for i = 1, 354 do gen3.moves[i], gen3.moveTypes[i] = idOf(moveNames[i]), TYPES[battle[i].type] end

local t0 = os.clock()
local ctx = { mapId = "ROUTE_24", tileset = "GRASSLAND", variant = 2, form = { kind = "paradox_past" }, gen3 = gen3, localText = true }
local body = assert(LocalLlm.complete(Client.buildRequest(ctx), { grammar = Client.grammar(ctx), seed = 3 }))
local def, err = Client.parseCompletion(body, false, ctx)
print("fakemon:", def and (def.name .. " " .. table.concat(def.types, "/") .. " form of " .. tostring(def.formOf)
  .. " double=" .. tostring(def.bodyDouble)) or ("FAIL " .. tostring(err)))
local reply = assert(LocalLlm.complete(Npc.buildRequest({ gameName = "Pokemon LeafGreen", mapId = "CERULEAN_CITY",
  vanillaText = "Misty is the Gym Leader here." }, "Is the Gym Leader tough?", {}), { seed = 1 }))
print("npc:", Npc.parseCompletion(reply))
print(("device=%s cpu-seconds=%.1f"):format(require("ns2text").device(), os.clock() - t0))
require("ns2text").close()
