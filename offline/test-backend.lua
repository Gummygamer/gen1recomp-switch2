local called=false
package.preload.ns2image=function()return {
 ready=function()return true end,
 generate=function(prompt,seed)
  assert(prompt=='test' and seed==17)
  return string.rep(string.char(255,0,128),512*512)
 end}end
love={image={newImageData=function(w,h,fmt)
 assert(w==512 and h==512 and fmt=='rgba8')
 local count=0
 return {setPixel=function(_,x,y,r,g,b,a)
  assert(r==1 and g==0 and b==128/255 and a==1);count=count+1
 end,encode=function(_,fmt)
  assert(fmt=='png' and count==512*512)
  return {getString=function()return 'encoded' end}
 end}
end}}
package.preload['mods.nvidia_fakemon.sprite_converter']=function()return {
 convertBytes=function(bytes,ext)
  assert(bytes=='encoded' and ext=='png');called=true;return {clipped=false}
 end}end
local backend=require('native_backend')
assert(backend.generate('test',17) and called)
package.loaded.ns2image={ready=function()return false end}
assert(not pcall(backend.generate,'test',17))
package.loaded.ns2image={ready=function()return true end,generate=function()return nil,'inference failed' end}
assert(not pcall(backend.generate,'test',17))
print('Native backend conversion and error propagation passed')
