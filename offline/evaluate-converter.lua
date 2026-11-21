-- Run from ports/gen1recomp. Input is 512x512 RGBA8 from the generated PNG.
local rawPath,outPath=assert(arg[1]),assert(arg[2])
package.preload['mods.nvidia_fakemon.sprite_generator']=function()return dofile('fakemon/sprite_generator.lua')end
local converter=dofile('fakemon/sprite_converter.lua')
local f=assert(io.open(rawPath,'rb'));local data=f:read('*a');f:close()
assert(#data==512*512*4,'Expected 512x512 RGBA8')
local image={getDimensions=function()return 512,512 end,getPixel=function(_,x,y)
 local i=(y*512+x)*4+1
 local r,g,b,a=data:byte(i,i+3)
 return r/255,g/255,b/255,a/255
end}
local result,err=converter.convertImage(image)
assert(result,err)
assert(not result.clipped,'Converter detected clipping')
local out=assert(io.open(outPath,'w'))
for _,key in ipairs({'front','back'}) do
 out:write(key,'\n')
 for _,row in ipairs(result[key]) do out:write(row,'\n') end
end
out:close()
print('Actual converter accepted complete paired views; visual review still required')
