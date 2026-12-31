# ADR 0001 — La continuation main–avant-bras est le zéro du rig

- État : acceptée
- Date : 2026-12-31
- Portée : `assets/characters/mannequin.glb`, `tools/fix_hand_rest.py`, `tools/generate_mannequin.py`, `src/rig/HandOrient.gd`

## Contexte

Le repos hérité de MakeHuman place la main ~6,035° hors de l'axe de l'avant-bras (mesuré headless,
les deux figures, 2026-12-31 : flex 5.52° / abd −3.08°). « La main continue l'avant-bras » n'était
donc jamais l'état zéro du rig : chaque technique qui le demandait payait une rotation de poignet,
d'abord par un terme de coût (`wrist_neutral` × `NEUTRAL_WEIGHT` × `NEUTRAL_PRIORITY` ×100), puis —
quand les amplitudes refusaient — par un reliquat physique nommé `neutral_excess` (finding #40 :
à `out 7`, la correction de poignet dépasse les amplitudes et le budget de roll ±90°).
`tests/test_joints.gd` tolérait même ce décalage (<7°/<4°) : le test institutionnalisait le défaut.

La recherche bornée de #40 avait montré que ni la translation d'approche ni `elev` ne referment le
gap de 5 cm de la frappe shomen-uchi : le problème n'était pas paramétrique, il était au repos.

## Décision

1. **Ré-autoriser le repos de la main** : rotation minimale (arc minimal doigts → axe avant-bras,
   par côté) baker dans le repos local des os `RightHand`/`LeftHand`. Le glb engagé est patché une
   fois par `tools/fix_hand_rest.py` (quaternions mesurés headless) ; `generate_mannequin.py`
   calcule le même correctif depuis son propre rig pour les régénérations futures (sans
   quaternion codé en dur, indépendant du système de coordonnées). Les matrices de bind (chunk BIN)
   ne sont pas touchées.
2. **La continuation devient le zéro, pas un coût** : au repos, doigts et axe avant-bras sont
   colinéaires (0.028°/0.020° mesurés après patch). Un bras sans cible continue l'avant-bras par
   construction ; une demande `point`/`palm` est décomposée par HandOrient (roulis libre dans les
   bornes, poignet ne prend que le swing), et le reliquat refusé par les amplitudes est nommé
   (`METRIC align_wrist`), jamais clampé en silence.
3. **Suppression du mécanisme de coût** : `wrist_neutral`, `NEUTRAL_WEIGHT`, `NEUTRAL_PRIORITY`,
   `neutral_weight` et le terme de coût neutre disparaissent (test de suppression : la complexité
   se concentre dans l'invariant de repos + la branche par défaut, elle ne se redistribue pas).

## Conséquences

- Le repos porte le mesh de la main : au repos, la main tourne d'environ 6° et **toutes les poses
  engagées sont re-bakées** (goldens, vues fixes, médias). Ré-export total du catalogue après revue
  visuelle ; `tests/test_joints.gd` resserré (poignet ≈ 0 au repos, résidu de convention local
  ~1° toléré, la continuation monde est vérifiée à 0.03° par la sonde et par `METRIC align_wrist`).
- La règle « body mesh and skeleton must stay byte-identical across regenerations » (CLAUDE.md)
  reçoit **une exception intentionnelle et unique** : ce changement de repos. Les régénérations
  futures portent le même post-traitement et redeviennent byte-identiques entre elles.
- Les scripts de technique n'ont plus de knob de neutralité du poignet ; la boucle
  `skills/kamae-technique/SKILL.md` (expect → METRIC → two-pass `point`) reste le seul surface
  d'acceptation. `METRIC forearm_axis` (espace du script, flip X comme `_where`) donne l'axe de
  l'avant-bras pour le two-pass.