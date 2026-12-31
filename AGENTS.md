# Kamae — notes for agents

`CLAUDE.md` carries setup, conventions and tests. This file is the navigation map and the binding
rules; when the two disagree, this file wins.

## Règles qui engagent

- **Le corps et le squelette doivent rester byte-identiques entre deux régénérations** — avec une
  exception intentionnelle et unique : le repos de la main ré-autorisé par
  `docs/adr/0001-hand-rest-continuation.md` (la continuation main–avant-bras est le zéro du rig).
  Les régénérations futures portent le même post-traitement et redeviennent stables entre elles.
- La boucle de réglage d'une technique (`expect` → `METRIC` → two-pass `point`) vit dans
  `skills/kamae-technique/SKILL.md` ; la lire avant d'itérer sur n'importe quel JSON de technique.
- Les médias du site vivent hors du git (voir ADR côté site) ; le catalogue se régénère par
  `tools/export_site_media.py`, qui prévolte les modules GDScript et échoue bruyamment.

## Navigation

- Technique script format and the conventions learned the hard way: `docs/technique-scripts.md`.
- Joints, ranges and the solver's cost terms: `docs/joints.md`.
- Generation entry points resolve their own environment (godot, PIL, XDG) through
  `tools/kamae_env.py`; `tools/technique.sh doctor` prints what resolves. Never hand-set those
  env vars when a tool can.
- Decisions recorded so they are not re-litigated: `docs/adr/`.
- Catalog of site media: `tools/export_site_media.py --help` (fails loudly, preflights GDScript).