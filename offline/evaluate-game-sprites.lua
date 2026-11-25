-- Exercise the actual Gen3 writer with a minimal host image/filesystem shim.
local rowsPath,outDir=assert(arg[1]),assert(arg[2])
local f=assert(io.open(rowsPath));local d={name='Evaluation',artFormat='rgb216a27-v1',frontWidth=112,frontHeight=112,backWidth=112,backHeight=112}
for _,view in ipairs({'front','back'})do
 assert(f:read('*l')==view);d[view]={}
 for y=1,112 do d[view][y]=assert(f:read('*l'))end
end
f:close()
local index=0
love={filesystem={createDirectory=function()end,getInfo=function()return nil end},image={}}
function love.image.newImageData(w,h)
 assert(w==64 and h==64)
 local pixels={}
 return {setPixel=function(_,x,y,r,g,b,a)
  local function byte(v)return math.floor(math.max(0,math.min(1,v))*255+0.5)end
  pixels[y*w+x+1]=string.char(byte(r),byte(g),byte(b),byte(a))
 end,encode=function(_,format,path)
  assert(format=='png');index=index+1
  local view=index==1 and 'front' or 'back'
  local out=assert(io.open(outDir..'/'..view..'-game.rgba','wb'))
  out:write(table.concat(pixels));out:close()
 end}
end
local writer=dofile('fakemon/sprite_writer.lua')
assert(writer.ensureGen3('eval',d,true))
assert(index==2)
print('Actual Gen3 writer produced two 64x64 RGBA views')
