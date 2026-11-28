-- Host stand-in for the Switch 2 native ns2text module (Dory via dory-cli).
-- The console now runs Qwen3.5 0.8B on the CPU and the mods send its prompt
-- format; for a matching host run, load the real bridge built from
-- native_text.cpp with NS2TEXT_MODEL set to that GGUF (llm-evaluation.json).
-- Implements the same interface the Fakemon and NPC chat mods expect:
--   ready()        -> boolean
--   open(loops)    -> (device_string, nil) or (nil, err)
--   generate(params) -> (text, nil) or (nil, err)
--     params: { prompt, max_tokens, temperature, top_p, seed, loops, grammar }
--   close()
--
-- Env: NS2TEXT_CLI (default dory-cli), NS2TEXT_MODEL (default Dory Q5_K_M GGUF),
--      NS2TEXT_LOOPS (default 1)
local M = {}

local cli = os.getenv("NS2TEXT_CLI") or "/home/darabat/.cargo/bin/dory-cli"
local model = os.getenv("NS2TEXT_MODEL") or "/run/media/darabat/24f15d44-9691-4cf4-8b52-bc03f1e3693f/models/dory/NVIDIA-Nemotron-Labs-Dory1.0-4B-Q5_K_M.gguf"
local default_loops = tonumber(os.getenv("NS2TEXT_LOOPS")) or 1
local default_ctx = tonumber(os.getenv("NS2TEXT_CTX")) or 8192

local function exists(p)
  local f = io.open(p, "rb")
  if f then f:close() return true end
  return false
end

function M.ready()
  return exists(cli) and exists(model)
end

function M.open(n_loops)
  if not M.ready() then return nil, "dory model or CLI missing" end
  return "dory (host dory-cli)"
end

local function q(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.generate(params)
  local prompt = params.prompt or ""
  local max_tokens = params.max_tokens or 256
  local temperature = params.temperature or 0.7
  local top_p = params.top_p or 0.9
  local seed = params.seed or 42
  local n_loops = params.loops or default_loops

  local cmd = ("%s --model %s --loops %d --ctx %d --gpu-layers -1 --threads 8 --seed %d --temp %.2f --top-p %.2f --max-tokens %d --no-think run %s"):format(
    q(cli), q(model), n_loops, default_ctx, seed, temperature, top_p, max_tokens, q(prompt))

  local f = io.popen(cmd, "r")
  if not f then return nil, "failed to start dory-cli" end
  local output = f:read("*a")
  local ok = f:close()

  -- dory-cli prints the response text, then a "[Stop] ..." stats line.
  -- Keep everything before the [Stop] marker.
  local text = output:match("^(.-)\n%[Stop") or output
  text = text:gsub("%s+$", "")

  if not ok or text == "" then
    return nil, "dory-cli failed: " .. tostring(text)
  end

  return text
end

function M.close() end

return M
