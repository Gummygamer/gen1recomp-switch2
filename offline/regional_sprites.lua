-- Backend contract: generate(prompt, seed) returns converter-compatible paired
-- rows. It must run local inference; no HTTP or procedural backend is supplied.
local publish = require('policy')
local M = {}
local function text(s)
  return type(s)=='string' and #s>0 and #s<=240 and not s:find('[%c]')
end
local function valid(rows, w, h)
  if w~=112 or h~=112 or type(rows)~='table' or #rows~=h then return false end
  local opaque=false
  for _,row in ipairs(rows) do
    if type(row)~='string' or #row~=w*2 or row:find('[^0-9a-f]') then return false end
    for i=1,#row,2 do
      local color=tonumber(row:sub(i,i+1),16)
      if color>243 then return false end
      if color>0 then opaque=true end
    end
  end
  return opaque
end
function M.prompt(spec)
  if type(spec)~='table' or not text(spec.species) or not text(spec.traits)
    or not text(spec.habitat) or not text(spec.changes)
    or type(spec.generation)~='number' or spec.generation%1~=0
    or spec.generation<2 or spec.generation>9 then
    return nil,'Choose a documented post-Kanto species and its visual traits.'
  end
  return 'Kanto regional '..spec.species..'. Preserve '..spec.traits..
    '. Habitat: '..spec.habitat..'. Adaptations: '..spec.changes..
    '. Pixel-art battle sprite sheet: full-body front left, rear right; same anatomy, colors and markings. Strong silhouette readable at 64x64. Dark outline, restrained color palette, wide white margins and gutter. No labels, scenery, shadows or extra creatures.'
end
function M.generate(spec, backend, seed)
  local prompt,err=M.prompt(spec)
  if not prompt then return nil,err end
  if type(backend)~='table' or backend.localOnly~=true or type(backend.generate)~='function' then
    return nil,'Local image inference unavailable; existing sprites preserved.'
  end
  if type(seed)~='number' or seed%1~=0 or seed<0 or seed>2147483647 then return nil,'Invalid seed.' end
  local ok,result=pcall(backend.generate,prompt,seed)
  if not ok or type(result)~='table' then return nil,'Local image generation failed; existing sprites preserved.' end
  if not publish(true,valid(result.front,result.frontWidth,result.frontHeight),
      valid(result.back,result.backWidth,result.backHeight)) then
    return nil,'Incomplete or invalid sprite pair; existing sprites preserved.'
  end
  return {baseSpecies=spec.species,region='Kanto',front=result.front,back=result.back,
    frontWidth=112,frontHeight=112,backWidth=112,backHeight=112,
    artFormat='rgb216a27-v1',artSource='local-model',imageSeed=seed,imagePrompt=prompt}
end
return M
