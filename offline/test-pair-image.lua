local join=require('pair_image').join
local function image(w,h,r,g,b)
 return {getDimensions=function()return w,h end,getPixel=function(_,x,y)
  assert(x>=0 and x<w and y>=0 and y<h)
  return r,g,b,1
 end}
end
local a=image(64,64,1,0,0);local b=image(64,64,0,0,1)
local both=join(a,b);local w,h=both:getDimensions();assert(w==128 and h==64)
for y=0,63 do for x=0,127 do
 local r,g,blue,alpha=both:getPixel(x,y)
 assert(r==(x<64 and 1 or 0) and blue==(x<64 and 0 or 1) and g==0 and alpha==1)
end end
assert(not pcall(join,a,image(128,64,0,0,0)))
assert(not pcall(join,a,image(64,128,0,0,0)))
assert(not pcall(join,image(2048,64,0,0,0),image(2048,64,0,0,0)))
print('Independent view order, pixel preservation and dimension rejection passed')
