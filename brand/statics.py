from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
import sys
D='/var/tmp/mr-brand/fonts/'
jobs=[("PlayfairDisplay%5Bwght%5D.ttf",{"wght":600},"PlayfairDisplay-SemiBold"),
      ("PlayfairDisplay%5Bwght%5D.ttf",{"wght":700},"PlayfairDisplay-Bold"),
      ("Literata%5Bopsz,wght%5D.ttf",{"wght":400,"opsz":14},"Literata-Regular"),
      ("Literata%5Bopsz,wght%5D.ttf",{"wght":600,"opsz":14},"Literata-SemiBold"),
      ("Literata-Italic%5Bopsz,wght%5D.ttf",{"wght":400,"opsz":14},"Literata-Italic")]
import os; os.makedirs('/var/tmp/mr-brand/static', exist_ok=True)
for f, axes, name in jobs:
    tt = TTFont(D+f)
    inst = instancer.instantiateVariableFont(tt, axes, updateFontNames=False)
    fam, sub = name.split('-')
    nt = inst['name']
    for rec in list(nt.names):
        if rec.nameID in (1,2,3,4,6,16,17,25):
            nt.removeNames(nameID=rec.nameID)
    nt.setName(fam if sub in ("Regular","Bold","Italic") else f"{fam} {sub}", 1, 3, 1, 0x409)
    nt.setName(sub if sub in ("Regular","Bold","Italic") else "Regular", 2, 3, 1, 0x409)
    nt.setName(f"{name};MR", 3, 3, 1, 0x409)
    nt.setName(f"{fam} {sub}", 4, 3, 1, 0x409)
    nt.setName(name, 6, 3, 1, 0x409)
    for t in ('STAT','fvar','avar','gvar','HVAR','MVAR'):
        if t in inst: del inst[t]
    inst.save(f'/var/tmp/mr-brand/static/{name}.ttf')
    print(name, TTFont(f'/var/tmp/mr-brand/static/{name}.ttf')['name'].getDebugName(6))
