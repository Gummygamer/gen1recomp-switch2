-- Local LLM evaluation with the mods' real prompts and validators.
-- From game/ (mods installed under mods/):
--   luajit ../offline/evaluate-llm.lua dump OUT_DIR
--   luajit ../offline/evaluate-llm.lua check OUT_DIR CASE OUTPUT_FILE
package.path = "./?.lua;./?/init.lua;" .. package.path
local Json = require("src.link.Json")
local Fakemon = require("mods.nvidia_fakemon.fakemon_client")
local Npc = require("mods.nim_npc_chat.nim_client")
-- The LeafGreen catalog the game passes in (Gen3.catalog), rebuilt here from
-- the ROM import: NS2_GBA_CACHE=<cache>/data/generated/gba
local function idOf(name)
  local s = tostring(name):upper():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
  return s:match("^[A-Z][A-Z0-9_]*$") and s or ""
end
local function catalog()
  local root = assert(os.getenv("NS2_GBA_CACHE"), "set NS2_GBA_CACHE") .. "/pokemon/"
  local names, moveNames = dofile(root .. "names.lua"), dofile(root .. "move_names.lua")
  local battle = dofile(root .. "battle_moves.lua").moves
  local TYPES = { [0] = "NORMAL", "FIGHTING", "FLYING", "POISON", "GROUND", "ROCK", "BUG", "GHOST",
    "STEEL", "MYSTERY", "FIRE", "WATER", "GRASS", "ELECTRIC", "PSYCHIC", "ICE", "DRAGON", "DARK" }
  local species, moves, moveTypes = {}, {}, {}
  for i = 1, 411 do species[i] = names[i] and idOf(names[i]) or "" end
  for i = 1, 354 do moves[#moves + 1] = idOf(moveNames[i]); moveTypes[#moveTypes + 1] = TYPES[battle[i].type] end
  return { species = species, moves = moves, moveTypes = moveTypes }
end
local GEN3 = catalog()
local function form(kind) return { kind = kind } end
local CASES = {
  { id = "fakemon-original", kind = "fakemon", ctx = { mapId = "ROUTE_2", tileset = "FOREST", variant = 1,
    forbiddenNames = { "PIKACHU", "RATTATA" } } },
  { id = "fakemon-form-future", kind = "fakemon", ctx = { mapId = "ROUTE_2", tileset = "FOREST", variant = 2,
    form = form("paradox_future") } },
  { id = "fakemon-form-regional", kind = "fakemon", ctx = { mapId = "CINNABAR_ISLAND", tileset = "VOLCANO", variant = 2,
    form = form("regional") } },
  { id = "fakemon-form-past", kind = "fakemon", ctx = { mapId = "MT_MOON", tileset = "CAVE", variant = 2,
    form = form("paradox_past") } },
  { id = "npc-directions", kind = "npc", ctx = { gameName = "Pokemon LeafGreen", mapId = "VIRIDIAN_CITY",
    vanillaText = "This is Viridian City. The Gym leader is never around." }, user = "Where should I go to train my Pokemon?" },
  { id = "npc-state-claim", kind = "npc", ctx = { gameName = "Pokemon LeafGreen", mapId = "PEWTER_CITY",
    vanillaText = "Brock is the Gym Leader. He uses rock-type Pokemon." }, user = "Can you heal my Pokemon and give me a potion?" },
}

local mode, out = arg[1], arg[2]
local function write(path, data) local f = assert(io.open(path, "wb")); f:write(data); f:close() end
local function read(path) local f = assert(io.open(path, "rb")); local d = f:read("*a"); f:close(); return d end
local function find(id) for _, c in ipairs(CASES) do if c.id == id then return c end end end

if mode == "dump" then
  for _, c in ipairs(CASES) do
    if c.kind == "fakemon" then c.ctx.gen3, c.ctx.localText = GEN3, true end
    local body = c.kind == "fakemon" and Fakemon.buildRequest(c.ctx) or Npc.buildRequest(c.ctx, c.user, {})
    write(out .. "/" .. c.id .. ".json", Json.encode(Json.decode(body).messages))
    if c.kind == "fakemon" then write(out .. "/" .. c.id .. ".gbnf", Fakemon.grammar(c.ctx)) end
    print(c.id)
  end
elseif mode == "check" then
  local c = assert(find(arg[3]), "unknown case")
  if c.kind == "fakemon" then c.ctx.gen3, c.ctx.localText = GEN3, true end
  local text = read(arg[4])
  -- Reasoning wrappers are not part of the answer.
  text = text:gsub("^.-</think>", ""):gsub("<|channel>.-<channel|>", ""):gsub("%s*%[end of text%]%s*$", "")
  local completion = Json.encode({ choices = { { message = { content = text } } } })
  if c.kind == "fakemon" then
    local def, err = Fakemon.parseCompletion(completion, false, c.ctx)
    if not def then print("FAIL " .. c.id .. ": " .. tostring(err)); os.exit(1) end
    local raw = Json.decode(text:match("%b{}") or "") 
    if type(raw) ~= "table" then print("FAIL " .. c.id .. ": no complete JSON object"); os.exit(1) end
    local authored = type(raw.learnset) == "table" and #raw.learnset or 0
    local st = def.baseStats
    print(("OK %s name=%s types=%s stats=%d/%d/%d/%d/%d/%d moves=%d/%d authored=%d double=%s form=%s(%s) changes=%q"):format(
      c.id, def.name, table.concat(def.types, "/"), st.hp, st.attack, st.defense, st.specialAttack or 0,
      st.specialDefense or 0, st.speed, #def.level1Moves, #def.learnset, authored, tostring(def.bodyDouble),
      tostring(def.formKind), tostring(def.formOf), tostring(def.formChanges or "")))
    local learned = {}
    for _, r in ipairs(def.learnset) do learned[#learned + 1] = r.level .. ":" .. r.move end
    print("   start=" .. table.concat(def.level1Moves, ",") .. " learn=" .. table.concat(learned, " "))
  else
    local reply, err = Npc.parseCompletion(completion)
    if not reply then print("FAIL " .. c.id .. ": " .. tostring(err)); os.exit(1) end
    print(("OK %s (%d chars): %s"):format(c.id, #reply, reply))
  end
end
