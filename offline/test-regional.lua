local m=require('regional_sprites')
local s={species='Rowlet',generation=7,traits='round owl and facial disk',habitat='Viridian Forest',changes='oak-leaf bow tie'}
assert(m.prompt(s):find('Kanto regional Rowlet',1,true))
assert(not m.generate(s,nil,1))
local pair={frontWidth=112,frontHeight=112,backWidth=112,backHeight=112,front={},back={}}
for i=1,112 do pair.front[i]=string.rep('01',112);pair.back[i]=string.rep('02',112) end
local backend={localOnly=true,generate=function()return pair end}
assert(m.generate(s,backend,1).baseSpecies=='Rowlet')
pair.back[112]=nil
assert(not m.generate(s,backend,1))
backend.generate=function()error('failure')end
assert(not m.generate(s,backend,1))
s.generation=1
assert(not m.prompt(s))
print('Regional prompt and failure-path tests passed')
