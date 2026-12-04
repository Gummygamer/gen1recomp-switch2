-- Host evaluator for forms.lua: the same pipeline the console runs, with
-- sd-cli standing in for the native bridge. Usage (from repo root):
-- luajit offline/evaluate-forms.lua CLI MODEL CACHE_POKEMON_DIR OUT_DIR BACKEND THREADS [spec.lua]
package.path = 'fakemon/?.lua;offline/?.lua;' .. package.path
local cli, model, cache, out, backendName, threads, specFile = unpack(arg)
assert(cli and model and cache and out and backendName and threads, 'missing arguments')
local forms = require('forms')
-- Optional overrides for recipe experiments: FORMS_CANVAS, FORMS_SCALE, FORMS_STEPS,
-- FORMS_CFG, FORMS_STRENGTH, FORMS_BACK_STRENGTH, FORMS_SAMPLER, SD_EXTRA.
for k, env in pairs({ canvas = 'FORMS_CANVAS', scale = 'FORMS_SCALE', steps = 'FORMS_STEPS', cfg = 'FORMS_CFG',
                      strength = 'FORMS_STRENGTH', backStrength = 'FORMS_BACK_STRENGTH' }) do
  if os.getenv(env) then forms.SETTINGS[k] = tonumber(os.getenv(env)) end
end
if os.getenv('FORMS_SAMPLER') then forms.SETTINGS.sampler = os.getenv('FORMS_SAMPLER') end
local extra = os.getenv('SD_EXTRA') or ''
local img = require('form_sprites')
local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function read(p) local f = assert(io.open(p, 'rb')); local d = f:read('*a'); f:close(); return d end
local function write(p, d) local f = assert(io.open(p, 'wb')); f:write(d); f:close() end
local function sh(cmd) assert(os.execute(cmd) == 0, 'command failed: ' .. cmd) end
os.execute('mkdir -p ' .. q(out))
local counter, timings = 0, {}
local backend = { localOnly = true }
function backend.generateView(p)
  counter = counter + 1
  local base = ('%s/v%02d'):format(out, counter)
  write(base .. '-init.rgb', p.init)
  sh(('python3 -I offline/rawpng.py topng %s %s %d %d RGB'):format(q(base .. '-init.rgb'), q(base .. '-init.png'), p.canvas, p.canvas))
  local t0 = os.time()
  sh(('/usr/bin/time -f "%%e %%M" -o %s %s -m %s ' .. extra .. ' --backend %s --params-backend %s -t %s -i %s --strength %s -p %s -n %s --width %d --height %d --steps %d --cfg-scale %s --sampling-method %s --seed %d -o %s > %s 2>&1')
    :format(q(base .. '.time'), q(cli), q(model), backendName, backendName, threads, q(base .. '-init.png'), p.strength,
      q(p.prompt), q(p.negative), p.canvas, p.canvas, p.steps, p.cfg, p.sampler, p.seed, q(base .. '.png'), q(base .. '.log')))
  timings[#timings + 1] = read(base .. '.time'):match('[%d%.]+ %d+')
  sh(('python3 -I offline/rawpng.py fromrgb %s %s'):format(q(base .. '.png'), q(base .. '.rgb')))
  return read(base .. '.rgb')
end
local function donors(id)
  return read(('%s/front/%d.rgba'):format(cache, id)), read(('%s/back/%d.rgba'):format(cache, id))
end
local specs = specFile and dofile(specFile) or {
  { species = 'Rowlet', kind = 'regional', habitat = 'Viridian Forest', changes = 'moss green wings and oak leaf crest' },
}
local report = {}
for i, spec in ipairs(specs) do
  local art, err = forms.generate(spec, backend, donors, spec.seed or 42)
  local name = ('%02d-%s-%s'):format(i, spec.species:lower(), spec.kind)
  if art then
    for _, v in ipairs({ 'front', 'back' }) do
      write(out .. '/' .. name .. '-' .. v .. '.rgba', img.decode(art, v))
      sh(('python3 -I offline/rawpng.py topng %s %s 64 64 RGBA'):format(q(out .. '/' .. name .. '-' .. v .. '.rgba'), q(out .. '/' .. name .. '-' .. v .. '.png')))
    end
    report[#report + 1] = name .. ' OK ' .. art.name .. ' colors=' .. #art.palette
  else
    report[#report + 1] = name .. ' FAILED ' .. tostring(err)
  end
  print(report[#report])
end
print('view timings (seconds, peak KiB): ' .. table.concat(timings, ', '))
