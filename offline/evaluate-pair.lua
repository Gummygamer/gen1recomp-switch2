-- Host evaluator: independently generated raw RGBA views, dimension, row output.
local width=assert(tonumber(arg[3]))
local function read(path)
 local f=assert(io.open(path,'rb'));local data=f:read('*a');f:close()
 assert(#data==width*width*4,'Unexpected RGBA buffer length')
 return {getDimensions=function()return width,width end,
  getPixel=function(_,x,y)
   local i=(y*width+x)*4+1
   local r,g,b,a=data:byte(i,i+3)
   return r/255,g/255,b/255,a/255
  end}
end
package.path='offline/?.lua;'..package.path
package.preload['mods.nvidia_fakemon.sprite_generator']=function()return dofile('fakemon/sprite_generator.lua')end
local converter=dofile('fakemon/sprite_converter.lua')
local image=require('pair_image').join(read(arg[1]),read(arg[2]))
local result,err=converter.convertImage(image)
assert(result,err);assert(not result.clipped,'Clipped pair')
local f=assert(io.open(arg[4],'w'))
for _,view in ipairs({'front','back'}) do
 f:write(view,'\n');for _,row in ipairs(result[view])do f:write(row,'\n')end
end
f:close()
print('Pair passed existing converter; visual identity still requires review')
