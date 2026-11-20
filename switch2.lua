-- Local Switch 2 port diagnostics. Does not modify gameplay or saved options.
local Port = {}

local function graphicsCheck()
  local g = love.graphics
  print("Switch 2 renderer:", g.getRendererInfo())
  local canvas = g.newCanvas(8, 8, {dpiscale = 1})
  local shader = g.newShader([[
    #ifdef VERTEX
    uniform float testDepth;
    vec4 position(mat4 transformProjection, vec4 vertexPosition) {
      vec4 p = transformProjection * vertexPosition;
      p.z = testDepth * p.w;
      return p;
    }
    #endif
    #ifdef PIXEL
    vec4 effect(vec4 color, Image texture, vec2 uv, vec2 screen) {
      return color;
    }
    #endif
  ]])
  g.setCanvas({canvas, depth = true})
  g.origin()
  g.clear(0, 0, 0, 1, true, true)
  g.setDepthMode("less", true)
  g.setShader(shader)
  shader:send("testDepth", -0.5)
  g.setColor(1, 0, 0, 1)
  g.rectangle("fill", 0, 0, 8, 8)
  shader:send("testDepth", 0.5)
  g.setColor(0, 0, 1, 1)
  g.rectangle("fill", 0, 0, 8, 8)
  g.setCanvas()
  g.setShader()
  g.setDepthMode()
  local pixels = canvas:newImageData()
  local r, _, b = pixels:getPixel(4, 4)
  assert(r > 0.9 and b < 0.1, "depth/readback test failed: " .. r .. "," .. b)
  pixels:release()
  shader:release()
  canvas:release()
  print("PASS Switch 2 shader, canvas, depth and pixel readback")

  -- Compile the real voxel shader without enabling a mod or touching saves.
  local modules, V = {}, {}
  function V.require(name)
    if not modules[name] then
      modules[name] = assert(love.filesystem.load("mods/voxel_frlg/lib/" .. name .. ".lua"))(V)
    end
    return modules[name]
  end
  local gfx = V.require("Gfx")
  local voxelShader = assert(gfx.shader(), "voxel shader compilation failed")
  voxelShader:release()
  print("PASS Switch 2 voxel shader compilation")
end

function Port.install()
  local load = love.load
  love.load = function(...)
    print("Switch 2 save directory:", love.filesystem.getSaveDirectory())
    love.graphics.push("all")
    local ok, err = xpcall(graphicsCheck, debug.traceback)
    love.graphics.pop()
    if not ok then print("FAIL Switch 2 graphics diagnostic:", err) end
    -- A diagnostic failure remains visible in the log; the original game
    -- retains its own renderer fallback and error handling.
    if load then return load(...) end
  end
  local draw, first = love.draw, true
  love.draw = function(...)
    if draw then draw(...) end
    if first then print("PASS Switch 2 first game draw completed"); first = false end
  end
end

return Port
