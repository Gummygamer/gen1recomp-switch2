-- Desktop stand-in for the native ns2image module (host evaluation only):
-- same request table and RGB result, served by stable-diffusion.cpp's sd-cli
-- with the same model file. The text model is closed first, as the native
-- slot policy does on the console.
-- Env: NS2IMAGE_CLI, NS2IMAGE_MODEL, NS2IMAGE_TMP, NS2IMAGE_RAWPNG (rawpng.py)
local M = {}
local cli, model = os.getenv("NS2IMAGE_CLI"), os.getenv("NS2IMAGE_MODEL")
local tmp, rawpng = os.getenv("NS2IMAGE_TMP") or "/tmp", os.getenv("NS2IMAGE_RAWPNG")
local count = 0
local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function exists(p) local f = p and io.open(p, "rb"); if f then f:close() return true end return false end
function M.ready() return exists(cli) and exists(model) and exists(rawpng) end
function M.open()
  pcall(function() require("ns2text").close() end)
  return "vulkan (host sd-cli)"
end
function M.generate(p)
  count = count + 1
  local base = ("%s/ns2image-%d-%d"):format(tmp, os.time(), count)
  local f = assert(io.open(base .. "-init.rgb", "wb")); f:write(p.init); f:close()
  local function sh(cmd) return os.execute(cmd) == 0 end
  if not sh(("python3 -I %s topng %s %s %d %d RGB"):format(q(rawpng), q(base .. "-init.rgb"), q(base .. "-init.png"), p.canvas, p.canvas)) then
    return nil, "init conversion failed"
  end
  local ok = sh(("%s -m %s --backend vulkan1 --params-backend vulkan1 -i %s --strength %s -p %s -n %s --width %d --height %d --steps %d --cfg-scale %s --sampling-method %s --seed %d -o %s > %s 2>&1")
    :format(q(cli), q(model), q(base .. "-init.png"), p.strength, q(p.prompt), q(p.negative or ""), p.canvas, p.canvas,
      p.steps, p.cfg, p.sampler, p.seed, q(base .. ".png"), q(base .. ".log")))
  if not ok then return nil, "sd-cli failed (" .. base .. ".log)" end
  if not sh(("python3 -I %s fromrgb %s %s"):format(q(rawpng), q(base .. ".png"), q(base .. ".rgb"))) then return nil, "decode failed" end
  local r = assert(io.open(base .. ".rgb", "rb")); local rgb = r:read("*a"); r:close()
  return rgb
end
function M.close() end
return M
