import json, sys
sys.path.insert(0, '/var/tmp/mr-brand')
import mono
out = []
for opsz, w in ((28, 700), (48, 650)):
    mono.FONTS['b'] = ("BodoniModa%5Bopsz,wght%5D.ttf", {"wght": w, "opsz": opsz})
    mono._cache.pop('b', None)
    um = mono.font('b')['head'].unitsPerEm
    for ov in (0.19, 0.21, 0.23, 0.25):
        out.append({"name": f"bodoni o{opsz} w{w} ov{ov}", **mono.mono('b', ov * um)})
json.dump(out, open('/var/tmp/mr-brand/variants.json', 'w'))
