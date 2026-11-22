-- Present independent generated views as one sheet to the existing converter.
-- Does not synthesize, mirror, or alter either view's artwork.
local M={}
function M.join(front,back)
 local w,h=front:getDimensions()
 local bw,bh=back:getDimensions()
 assert(w==bw and h==bh and w>=64 and h>=64 and w*2<=2048 and h<=2048,
  'Invalid generated view dimensions')
 return {getDimensions=function()return w*2,h end,
  getPixel=function(_,x,y)
   if x<w then return front:getPixel(x,y) end
   return back:getPixel(x-w,y)
  end}
end
return M
