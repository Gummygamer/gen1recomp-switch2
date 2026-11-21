-- Generated from proved Policy.bend.
local t={false,false,false,false,false,false,false,true}
return function(model,front,back)
 return t[(model and 4 or 0)+(front and 2 or 0)+(back and 1 or 0)+1]
end
