-- Host tests: luajit offline/test-forms.lua (from the repository root).
package.path = 'fakemon/?.lua;offline/?.lua;' .. package.path
local img = require('form_sprites')
local forms = require('forms')

-- Synthetic 64x64 donor: outlined disc (test data, never shipped as art).
local function donor(r, g, b)
  local px = {}
  for y = 0, 63 do
    for x = 0, 63 do
      local d = math.sqrt((x - 32) ^ 2 + (y - 36) ^ 2)
      if d <= 18 then px[#px + 1] = string.char(r, g, b, 255)
      elseif d <= 20 then px[#px + 1] = string.char(16, 16, 24, 255)
      else px[#px + 1] = string.char(0, 0, 0, 0) end
    end
  end
  return table.concat(px)
end
local front, back = donor(200, 120, 40), donor(180, 100, 30)

-- compose/reduce round trip on the donor grid is exact.
local canvas = img.compose(front)
assert(#canvas == 512 * 512 * 3)
local reduced, aligned = img.reduce(canvas)
assert(reduced == front and aligned, 'compose/reduce must round-trip the donor')

-- A creature that touches the canvas edge is rejected, never cropped.
local full = {}
for _ = 1, 512 do full[#full + 1] = string.char(90, 90, 90):rep(512) end
assert(not img.reduce(table.concat(full)), 'full-bleed view must fail')

-- Palette transfer maps donor colours to what the model drew; outline ink kept.
local recolored = donor(40, 160, 60)
local map = img.paletteTransfer(front, recolored, back)
local fill = map[200 * 65536 + 120 * 256 + 40]
assert(fill[1] == 40 and fill[2] == 160 and fill[3] == 60)
assert(map[16 * 65536 + 16 * 256 + 24][1] == 16, 'outline must stay dark')
assert(map[180 * 65536 + 100 * 256 + 30], 'back-only colours must be mapped')

-- Joint quantisation and save-format validation.
local palette, fi, bi = img.quantize(front, back)
assert(#palette >= 2 and #palette <= 15)
local art = img.encode(palette, fi, bi)
assert(img.valid(art) and img.validView(art, 'front') and img.validView(art, 'back'))
assert(#img.decode(art, 'front') == 64 * 64 * 4)
art.front[1] = art.front[1]:sub(1, 63) .. 'f'
assert(not img.validView(art, 'front'), 'index beyond palette must fail')

-- Recipes: every field comes from the text model at play time.
local base = { species = 'rowlet', traits = 'round brown owl, leaf bow tie', donor = 163, changes = 'moss wings' }
local function with(t) local o = {} for k, v in pairs(base) do o[k] = v end for k, v in pairs(t) do o[k] = v end return o end
local regional = assert(forms.recipe(with({ kind = 'regional', habitat = 'Viridian Forest' })))
assert(regional.name == 'Kanto rowlet' and regional.donor == 163)
assert(regional.back.negative:find('face', 1, true))
assert(forms.recipe(with({ kind = 'paradox_past' })).name == 'Ancient rowlet')
assert(forms.recipe(with({ kind = 'paradox_future' })).name == 'Iron rowlet')
assert(forms.recipe(with({ kind = 'original', species = 'leaf owl' })).name == 'leaf owl')
assert(not forms.recipe(with({ kind = 'mirror' })))
assert(not forms.recipe(with({ kind = 'regional' })), 'regional needs a habitat')
local noDonor = with({ kind = 'paradox_past' }); noDonor.donor = nil
assert(not forms.recipe(noDonor), 'needs a body double')
assert(not forms.recipe(with({ kind = 'paradox_past', donor = 999 })), 'donor must be a ROM species')
assert(not forms.recipe(with({ kind = 'paradox_past', changes = '<lora:x:1>' })), 'no prompt injection')
assert(not forms.recipe(with({ kind = 'paradox_past', traits = '' })), 'needs traits')

-- End to end with an identity "model": both views published, shared palette.
local calls, opened, closed = {}, false, false
local identity = { localOnly = true,
  open = function() opened = true; return 'cpu' end,
  close = function() closed = true end,
  generateView = function(p) calls[#calls + 1] = p; return p.init end }
local donors = function() return front, back end
local spec = with({ kind = 'paradox_past', changes = 'raptor talons' })
local out = assert(forms.generate(spec, identity, donors, 7))
assert(opened and closed and #calls == 2)
assert(calls[1].seed == 7 and calls[2].seed == 7 and calls[2].strength < calls[1].strength)
assert(calls[2].prompt:find('rear view', 1, true))
assert(out.formKind == 'paradox_past' and out.name == 'Ancient rowlet' and out.artSource == 'local-model')
assert(img.valid(out))

-- Failure paths keep the existing creature: nothing is published.
assert(not forms.generate(spec, nil, donors, 7))
assert(not forms.generate(spec, { localOnly = false, generateView = identity.generateView }, donors, 7))
assert(not forms.generate(spec, identity, donors, -1))
assert(not forms.generate(spec, identity, function() return nil end, 7), 'missing ROM donor must fail')
assert(not forms.generate(spec, { localOnly = true, generateView = function() error('oom') end }, donors, 7))
assert(not forms.generate(spec, { localOnly = true, open = function() return nil, 'missing' end,
  generateView = identity.generateView }, donors, 7), 'model load failure must fail')
local blank = string.rep('\255', 512 * 512 * 3)
assert(not forms.generate(spec, { localOnly = true, generateView = function() return blank end }, donors, 7),
  'empty generation must fail')
closed = false
local n = 0
assert(not forms.generate(spec, { localOnly = true, open = identity.open, close = identity.close,
  generateView = function(p) n = n + 1; if n == 2 then error('gpu lost') end; return p.init end }, donors, 7))
assert(closed, 'model must be closed after a failed pair')
-- A rejected view is retried once with the next seed.
local tries = {}
local flaky = { localOnly = true, generateView = function(p)
  tries[#tries + 1] = p.seed
  if #tries == 1 then return blank end
  return p.init
end }
assert(forms.generate(spec, flaky, donors, 7), 'second seed rescues a cut-off view')
assert(tries[1] == 7 and tries[2] == 8 and #tries == 3, 'retry uses the next seed, then the back view')
print('Form sprite pipeline, recipe and failure-path tests passed')
