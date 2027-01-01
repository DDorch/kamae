#!/usr/bin/env python3
"""Reconstruct pre-patch originals from patched files + recorded pre-patch data.
Then verify: forward-patching the reconstruction must reproduce the current file exactly."""
import json, copy

# slug -> phase name -> (original t, original uke follow-up steps in order)
# follow-ups recorded from the pre-patch survey (order as they appeared in the phase)
DATA = {
 'tachi-waza-ushiro-ryo-kata-dori-ikkyo': {'Ukemi': (0.75, [{'ground': 'uke1'}])},
 'suwari-waza-yokomen-uchi-irimi-nage': {'Chute': (0.75, [{'ground': 'uke1'}])},
 'tachi-waza-katate-dori-gyaku-hanmi-yonkyo': {'Chute': (0.8, [{'ground': 'uke1'}])},
 'tachi-waza-kata-dori-men-uchi-nikyo': {'Ukemi': (0.8, [{'ground': 'uke1'}])},
 'tachi-waza-katate-dori-gyaku-hanmi-sankyo': {'Chute': (0.8, [{'ground': 'uke1'}])},
 'tachi-waza-ushiro-ryo-kata-dori-nikyo': {'Chute': (0.8, [{'ground': 'uke1'}])},
 'tachi-waza-ai-hanmi-katate-dori-ikkyo': {'Osae': (0.5, [
    {'hand': 'uke1.Right', 'at': [0.7, -0.1, 0.12]},
    {'hand': 'uke1.Left', 'at': [-0.1, -0.15, 0.3]}])},
 'tachi-waza-yokomen-uchi-gokyo': {'Chute': (0.85, [{'ground': 'uke1'}])},
 'tachi-waza-shomen-uchi-ikkyo': {'Chute': (0.5, [
    {'hand': 'uke1.Right', 'at': [0.45, -0.05, 0.15]},
    {'hand': 'uke1.Left', 'at': [-0.25, -0.05, 0.15]},
    {'ground': 'uke1'}])},
 'suwari-waza-yokomen-uchi-ikkyo': {'Chute': (0.85, [
    {'hand': 'uke1.Right', 'at': [0.15, -0.4, 0.2]},
    {'ground': 'uke1'}])},
 'suwari-waza-yokomen-uchi-nikyo': {'Chute': (0.85, [{'ground': 'uke1'}])},
 'suwari-waza-yokomen-uchi-gokyo': {'Chute': (0.75, [{'ground': 'uke1'}])},
 'tachi-waza-shomen-uchi-sankyo': {'Chute': (0.6, [
    {'hand': 'uke1.Right', 'at': [0.45, -0.05, 0.15]},
    {'hand': 'uke1.Left', 'at': [-0.25, -0.05, 0.15]},
    {'ground': 'uke1'}])},
 'tachi-waza-chudan-tsuki-soto-kaiten-nage': {'Chute': (0.8, [
    {'hand': 'uke1.Right', 'at': [0.5, -0.05, 0.25]},
    {'hand': 'uke1.Left', 'at': [-0.2, -0.05, 0.2]},
    {'ground': 'uke1'}])},
 'tachi-waza-ushiro-ryo-hiji-dori-ikkyo': {'Chute': (0.85, [{'ground': 'uke1'}])},
 'tachi-waza-shomen-uchi-gokyo': {'Chute': (0.8, [
    {'hand': 'uke1.Right', 'at': [0.5, -0.05, 0.25]},
    {'hand': 'uke1.Left', 'at': [-0.2, -0.05, 0.2]},
    {'ground': 'uke1'}])},
 'tachi-waza-katate-dori-gyaku-hanmi-ikkyo': {'Chute': (0.6, [
    {'hand': 'uke1.Right', 'at': [0.45, -0.05, 0.15]},
    {'hand': 'uke1.Left', 'at': [-0.25, -0.05, 0.15]},
    {'ground': 'uke1'}])},
 'tachi-waza-katate-dori-gyaku-hanmi-nikyo': {'Chute': (0.6, [
    {'hand': 'uke1.Right', 'at': [0.45, -0.05, 0.15]},
    {'hand': 'uke1.Left', 'at': [-0.25, -0.05, 0.15]},
    {'ground': 'uke1'}])},
 'tachi-waza-ai-hanmi-katate-dori-irimi-nage': {'Chute': (0.7, [
    {'hand': 'uke1.Right', 'at': [0.45, -0.05, 0.15]},
    {'hand': 'uke1.Left', 'at': [-0.25, -0.05, 0.15]},
    {'ground': 'uke1'}])},
 'tachi-waza-shomen-uchi-shihoo-nage': {'Ukemi': (0.85, [{'ground': 'uke1'}])},
 'tachi-waza-shomen-uchi-uchi-kaiten-nage': {'Chute': (0.85, [{'ground': 'uke1'}])},
 'ukemi_prone': {'Ner': (0.25, []), 'Osae': (0.5, [])},
}

def clamp(at):
    return [at[0], max(0.0, at[1]), at[2]]

def forward_patch(d):
    """Re-apply the recipe (same logic as patch_prone_recipe.py) to verify round-trip."""
    d = copy.deepcopy(d)
    for ph in d['phases']:
        steps = ph.get('do', [])
        uk_idx = [i for i, s in enumerate(steps) if 'ukemi' in s and s.get('kind') == 'prone']
        if not uk_idx:
            continue
        all_steps = [s for p2 in d['phases'] for s in p2.get('do', [])]
        def fh(side, pool):
            for s in pool:
                if s.get('hand') == f'uke1.{side}' and 'at' in s:
                    return s['at']
        r_at = fh('Right', steps) or fh('Right', all_steps)
        l_at = fh('Left', steps) or fh('Left', all_steps)
        rx = r_at[0] if r_at else 0.45
        lx = l_at[0] if l_at else -0.25
        fz = (r_at[2] if r_at else None) or (l_at[2] if l_at else None) or 0.15
        block = [
            {'hand': 'uke1.Right', 'at': clamp(r_at) if r_at else [rx, 0.0, fz]},
            {'hand': 'uke1.Left', 'at': clamp(l_at) if l_at else [lx, 0.0, fz]},
            {'bend': 'uke1.RightLowerLeg', 'forward': 10},
            {'bend': 'uke1.LeftLowerLeg', 'forward': 10},
            {'ground': 'uke1'},
            {'settle': 2},
        ]
        for i in uk_idx:
            t = steps[i].get('t')
            if t is not None and t < 1.0:
                steps[i]['t'] = 1.0
        keep = []
        for s in steps:
            if ('hand' in s and str(s['hand']).startswith('uke1.') and 'at' in s) \
               or s.get('ground') == 'uke1' or 'settle' in s \
               or ('bend' in s and 'LowerLeg' in str(s.get('bend', '')) and str(s['bend']).startswith('uke1')):
                continue
            keep.append(s)
        new = []
        for s in keep:
            new.append(s)
            if 'ukemi' in s and s.get('kind') == 'prone':
                new.extend(copy.deepcopy(block))
        ph['do'] = new
    return d

ok = True
for slug, phases in DATA.items():
    path = f'/tmp/kamae/techniques/{slug}.json'
    patched = json.load(open(path))
    # reconstruct
    rec = copy.deepcopy(patched)
    for ph in rec['phases']:
        if ph.get('name') not in phases:
            continue
        t0, followups = phases[ph['name']]
        steps = ph['do']
        uk_i = [i for i, s in enumerate(steps) if 'ukemi' in s and s.get('kind') == 'prone']
        assert uk_i, (slug, ph['name'], 'no prone ukemi')
        i = uk_i[0]
        assert steps[i]['t'] == 1.0, (slug, 't not 1.0')
        steps[i]['t'] = t0
        # remove inserted block (6 steps after ukemi)
        blk = steps[i+1:i+7]
        assert len(blk) == 6 and blk[0].get('hand') == 'uke1.Right' and blk[4].get('ground') == 'uke1' and blk[5].get('settle') == 2, (slug, ph['name'], 'block mismatch', json.dumps(blk)[:100])
        del steps[i+1:i+7]
        # re-insert original follow-ups right after ukemi
        steps[i+1:i+1] = copy.deepcopy(followups)
    # round-trip: forward patch of reconstruction must equal current patched file
    rt = forward_patch(rec)
    if json.dumps(rt, sort_keys=True) != json.dumps(patched, sort_keys=True):
        ok = False
        print('ROUNDTRIP MISMATCH', slug)
        a = json.dumps(rt, indent=1).splitlines()
        b = json.dumps(patched, indent=1).splitlines()
        import difflib
        print('\n'.join(list(difflib.unified_diff(a, b, lineterm=''))[:20]))
        continue
    out = json.dumps(rec, indent=2, ensure_ascii=False) + '\n'
    with open(path + '.bak', 'w') as f:
        f.write(out)
    print('RECONSTRUCTED', slug)
print('ALL OK' if ok else 'FAILURES PRESENT')