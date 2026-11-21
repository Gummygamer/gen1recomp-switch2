import {execFileSync} from 'node:child_process';
import {writeFileSync} from 'node:fs';
const bend=process.env.BEND||'/home/darabat/.bend/bin/bend';
execFileSync(bend,['PROOF.bend','--verdict'],{stdio:'inherit'});
execFileSync(bend,['Policy.bend','-o','policy.mjs']);
const {default:p}=await import('./policy.mjs');
const values=Array.from({length:8},(_,i)=>String(p.publish(!!(i&4),!!(i&2),!!(i&1))));
writeFileSync('policy.lua',`-- Generated from proved Policy.bend.\nlocal t={${values}}\nreturn function(model,front,back)\n return t[(model and 4 or 0)+(front and 2 or 0)+(back and 1 or 0)+1]\nend\n`);
