-- RGB output is converted with the mod's existing segmentation/quantization.
local M={localOnly=true}
function M.generate(prompt,seed)
 local native=require('ns2image')
 assert(native.ready(),'Local sprite model is missing')
 local rgb,err=native.generate(prompt,seed)
 assert(rgb,err)
 assert(#rgb==512*512*3,'Unexpected RGB buffer size')
 local image=love.image.newImageData(512,512,'rgba8')
 local i=1
 for y=0,511 do for x=0,511 do
  local r,g,b=rgb:byte(i,i+2);i=i+3
  image:setPixel(x,y,r/255,g/255,b/255,1)
 end end
 local encoded=image:encode('png')
 local converter=require('mods.nvidia_fakemon.sprite_converter')
 local rows,reason=converter.convertBytes(encoded:getString(),'png')
 assert(rows,reason)
 assert(not rows.clipped,'Generated creature is clipped')
 return rows
end
return M
