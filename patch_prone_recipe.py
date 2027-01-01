#!/usr/bin/env python3
"""Apply the validated anti-float prone-ukemi recipe to target technique scripts."""
import json, os, shutil, sys

BASE = '/tmp/kamae/techniques'
SLUGS = """tachi-waza-ushiro-ryo-kata-dori-ikkyo suwari-waza-yokomen-uchi-irimi-nage
tachi-waza-katate-dori-gyaku-hanmi-yonkyo tachi-waza-kata-dori-men-uchi-nikyo
tachi-waza-katate-dori-gyaku-hanmi-sankyo tachi-waza-ushiro-ryo-kata-dori-nikyo
tachi-waza-ai-hanmi-katate-dori-ikkyo tachi-waza-yokomen-uchi-gokyo
tachi-waza-shomen-uchi-ikkyo suwari-waza-yokomen-uchi-ikkyo ukemi_prone
suwari-waza-yokomen-uchi-nikyo suwari-waza-yokomen-uchi-gokyo
tachi-waza-shomen-uchi-sankyo tachi-waza-chudan-tsuki-soto-kaiten-nage
tachi-waza-ushiro-ryo-hiji-dori-ikkyo tachi-waza-shomen-uchi-gokyo
tachi-waza-katate-dori-gyaku-hanmi-ikkyo tachi-waza-katate-dori-gyaku-hanmi-nikyo
tachi-waza-ai-hanmi-katate-dori-irimi-nage tachi-waza-shomen-uchi-shihoo-nage
tachi-waza-shomen-uchi-uchi-kaiten-nage""".split()

DEF_RX, DEF_LX, DEF_FZ = 0.45, -0.25, 0.15

def find_hand(steps, side):
    for s in steps:
        if s.get('hand') == f'uke1.{side}' and 'at' in s:
            return s['at']
    return None

def patch_phase(phase, all_steps):
    """Patch one phase containing prone ukemi. Returns list of notes."""
    notes = []
    steps = phase.get('do', [])
    # locate prone ukemi steps
    uk_idx = [i for i, s in enumerate(steps) if 'ukemi' in s and s.get('kind') == 'prone']
    if not uk_idx:
        return notes
    # existing uke1 hand positions: phase first, then whole script
    r_at = find_hand(steps, 'Right') or find_hand(all_steps, 'Right')
    l_at = find_hand(steps, 'Left') or find_hand(all_steps, 'Left')
    rx = r_at[0] if r_at else DEF_RX
    lx = l_at[0] if l_at else DEF_LX
    fz = (r_at[2] if r_at else None) or (l_at[2] if l_at else None) or DEF_FZ
    # clone steps for the recipe block (up clamped >= 0; recipe uses 0.0 anyway)
    def clamp(at):
        return [at[0], max(0.0, at[1]), at[2]]
    block = [
        {'hand': 'uke1.Right', 'at': clamp(r_at) if r_at else [rx, 0.0, fz]},
        {'hand': 'uke1.Left',  'at': clamp(l_at) if l_at else [lx, 0.0, fz]},
        {'bend': 'uke1.RightLowerLeg', 'forward': 10},
        {'bend': 'uke1.LeftLowerLeg',  'forward': 10},
        {'ground': 'uke1'},
        {'settle': 2},
    ]
    # fix t on prone ukemi steps
    for i in uk_idx:
        t = steps[i].get('t')
        if t is not None and t < 1.0:
            steps[i]['t'] = 1.0
            notes.append(f"t {t}->1.0")
    # remove superseded uke1 hand/ground/settle/LowerLeg-bend steps from this phase
    removed = 0
    keep = []
    for s in steps:
        if ('hand' in s and str(s['hand']).startswith('uke1.') and 'at' in s) \
           or s.get('ground') == 'uke1' \
           or 'settle' in s \
           or ('bend' in s and 'LowerLeg' in str(s.get('bend', '')) and str(s['bend']).startswith('uke1')):
            removed += 1
            continue
        keep.append(s)
    # re-insert block after each ukemi step (indices shift; rebuild)
    new_steps = []
    inserted = 0
    for s in keep:
        new_steps.append(s)
        if 'ukemi' in s and s.get('kind') == 'prone':
            new_steps.extend(json.loads(json.dumps(block)))  # deep copy
            inserted += 1
    phase['do'] = new_steps
    notes.append(f"removed {removed} superseded steps, inserted recipe x{inserted}")
    return notes

def main():
    report = []
    for slug in SLUGS:
        path = os.path.join(BASE, slug + '.json')
        entry = {'slug': slug, 'status': 'ok', 'notes': []}
        try:
            with open(path) as f:
                raw = f.read()
            d = json.loads(raw)
            # baseline capture
            bl_path = os.path.join(BASE, 'build', slug.replace('-', '_'), 'report.json')
            if os.path.exists(bl_path):
                shutil.copy(bl_path, bl_path + '.pre')
            # backup
            shutil.copy(path, path + '.bak')
            all_steps = [s for ph in d.get('phases', []) for s in ph.get('do', [])]
            patched = 0
            for ph in d.get('phases', []):
                n = patch_phase(ph, all_steps)
                if n:
                    patched += 1
                    entry['notes'].extend(f"[{ph.get('name')}] {x}" for x in n)
            if patched == 0:
                entry['status'] = 'skipped'
                entry['notes'].append('no prone ukemi phase found')
            else:
                indent = 2 if '\n  "' in raw[:200] else 1
                out = json.dumps(d, indent=indent, ensure_ascii=False) + '\n'
                with open(path, 'w') as f:
                    f.write(out)
        except Exception as e:
            entry['status'] = 'skipped'
            entry['notes'].append(f'error: {e}')
        report.append(entry)
    print(json.dumps(report, indent=1, ensure_ascii=False))

if __name__ == '__main__':
    main()