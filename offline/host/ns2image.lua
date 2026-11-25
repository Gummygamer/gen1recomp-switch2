-- Host stand-in for the Switch 2 native ns2image module (sd-cli + local sprite model).
-- Implements the same interface form_backend.lua expects:
--   ready()        -> boolean
--   open()         -> (device_string, nil) or (nil, err)
--   generate(params) -> (rgb_string, nil) or (nil, err)
--     params: { prompt, negative, seed, init, canvas, strength, steps, cfg, sampler }
--   close()
--
-- Env: NS2IMAGE_CLI (default /tmp/ns2-sd/build-host/bin/sd-cli),
--      NS2IMAGE_MODEL (default form-sprites-q8_0.gguf),
--      NS2IMAGE_TMP (default /tmp), NS2IMAGE_RAWPNG (default offline/rawpng.py)
local M = {}

local cli = os.getenv("NS2IMAGE_CLI") or "/tmp/ns2-sd/build-host/bin/sd-cli"
local model = os.getenv("NS2IMAGE_MODEL") or "/run/media/darabat/24f15d44-9691-4cf4-8b52-bc03f1e3693f/ns2-sprite-work/form-sprites-q8_0.gguf"
local tmp = os.getenv("NS2IMAGE_TMP") or "/tmp"
local rawpng = os.getenv("NS2IMAGE_RAWPNG") or "/home/darabat/coding/ns2/gen1recomp-switch2/offline/rawpng.py"
local count = 0

local function exists(p)
  local f = io.open(p, "rb")
  if f then f:close() return true end
  return false
end

function M.ready()
  return exists(cli) and exists(model) and exists(rawpng)
end

function M.open()
  if not M.ready() then return nil, "Local sprite model is missing" end
  pcall(function() require("ns2text").close() end)
  return "vulkan (host sd-cli)"
end

local function q(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function sh(cmd)
  return os.execute(cmd) == 0
end

function M.generate(params)
  local prompt = params.prompt or ""
  local negative = params.negative or ""
  local seed = params.seed or 0
  local init = params.init
  local canvas = params.canvas or 512
  local strength = params.strength or 0.7
  local steps = params.steps or 8
  local cfg = params.cfg or 1.5
  local sampler = params.sampler or "lcm"

  count = count + 1
  local base = ("%s/ns2image-%d-%d"):format(tmp, os.time(), count)
  local f = assert(io.open(base .. "-init.rgb", "wb"))
  f:write(init)
  f:close()

  if not sh(("python3 -I %s topng %s %s %d %d RGB"):format(q(rawpng), q(base .. "-init.rgb"), q(base .. "-init.png"), canvas, canvas)) then
    return nil, "init conversion failed"
  end

  local ok = sh(("%s -m %s --backend Vulkan1 --params-backend Vulkan1 -i %s --strength %s -p %s -n %s --width %d --height %d --steps %d --cfg-scale %s --sampling-method %s --seed %d -o %s > %s 2>&1")
    :format(q(cli), q(model), q(base .. "-init.png"), strength, q(prompt), q(negative), canvas, canvas,
      steps, cfg, sampler, seed, q(base .. ".png"), q(base .. ".log")))

  if not ok then return nil, "sd-cli failed (" .. base .. ".log)" end

  if not sh(("python3 -I %s fromrgb %s %s"):format(q(rawpng), q(base .. ".png"), q(base .. ".rgb"))) then return nil, "decode failed" end

  local r = assert(io.open(base .. ".rgb", "rb"))
  local rgb = r:read("*a")
  r:close()
  return rgb
end

-- The standalone sprite evaluation calls the bridge directly.
M.generateView = M.generate

function M.close() end

return M
