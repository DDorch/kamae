# Budget d'orientation du bras dans HandOrient — faits

Recherche pour [DDorch/aikidoagro#32](https://github.com/DDorch/aikidoagro/issues/32) (map #31, « Alignement
poignet–avant-bras dans HandOrient »). Aucun correctif ici : ce que le code fait, mesuré.

**Base** : `e66aba6` (branche `prototype/attaque-shomen`), Godot 4.6 stable, sonde headless en lecture seule
(`probe_handorient_budget.gd`, non commité, 2026-12-29). Scénario mesuré : `techniques/shomen_uchi_attaque.json`,
phase « Frappe », `uke1.Right`, main ouverte, `palm [-1, 0, 0]`, `point [0.12, 0.34, 0.93]`, `elev 20`, `elbow 8`
(bras quasi tendu), doigts joints (`together`). La sonde rejoue le technique, garde la scène dans l'état de frappe
(dernière phase non sauvegardée, donc pas de `_relax`), et installe un modificateur enregistrement entre
`Twist_RightArm` et `Orient_RightArm` (ordre des enfants = ordre d'exécution, `CharacterRig.gd:136-137`) pour
capturer **les entrées exactes que voit HandOrient**, puis réplique mot pour mot sa fonction de coût
(`HandOrient.gd:123-141`).

---

## (a) Pourquoi `last_turn_deg` rend 0 pour un bras en IK

**1. `last_turn_deg` est remis à 0.0 au début de chaque passe** (`HandOrient.gd:56-57`) et il est écrit
seulement si la recherche rend `|phi| > 1e-3` (`HandOrient.gd:146-147`). « 0 » signifie donc soit « la
recherche n'a pas couru », soit « la recherche a rendu ≈ 0 ».

**2. La porte d'entrée de la recherche de phi est franchie pour le bras — la recherche n'est pas sautée.**
`HandOrient.gd:142-145` :

```gdscript
var phi := 0.0
if _root >= 0 and not root_spec.is_empty() and sk.get_bone_parent(_middle) == _root:
    var turn_cost := func(p: float) -> float: return outcome.call(p)["cost"]
    phi = LimbTurn.descend(turn_cost) if local_search else LimbTurn.search(turn_cost)
```

Les trois conditions, vérifiées à l'exécution sur la chaîne du bras (`RightUpperArm → RightLowerArm →
RightHand`, `CharacterRig.gd:67-72` ; `Limb.build` recopie root/middle/end dans `HandOrient`, `Limb.gd:73-82`) :

- `_root ≥ 0` : `root_bone` est nommé (`Limb.gd:76`), l'os existe ;
- `root_spec` non vide : `root_spec = joints.specs[root_bone]` dès que `_root ≥ 0` et `joints.has(root_bone)`
  (`HandOrient.gd:92`) — la spec d'épaule existe (`Joints.gd:84-87`, sonde : `root_spec_empty=false`) ;
- `sk.get_bone_parent(_middle) == _root` : vrai — le squelette du mannequin (`assets/characters/mannequin.glb`)
  a bien `RightLowerArm` pour enfant de `RightUpperArm` ; sonde : `parent(mid)==root: true`.

Rôle de `root_spec` s'il était vide (pas de nom de root, os absent du catalogue) : **aucune recherche de phi
n'a lieu** (la porte échoue) et le terme `ROOT_WEIGHT` disparaît du coût (`HandOrient.gd:139-140`) — le bras ne
tourne jamais autour de sa ligne d'épaule. Ce n'est pas le cas ici.

**3. MESURE CLÉ : au point d'entrée de HandOrient, `cost(0) = 0.000` exactement.** La sonde enregistre, pour la
frappe du technique déposé :

- avant-bras pré-passe (après IK + TwistFollow) : flex 0.00, abd 0.00, twist 0.00 — le solve TwoBoneIK laisse
  l'avant-bras sans roulis, et TwistFollow ne tourne pas l'humérus (`last_twist_deg=0`) ;
- épaule pré-passe : flex 120.36°, abd 2.78°, twist 0.00 ;
- `need` (roulis demanded autour de l'axe avant-bras) = 85.7° ; `roll_within` donne **85.0°** — le roulis
  sature sur le bord +85 de la plage de twist avant-bras `[-80, 85]` ;
- poignet qui prend le reste : flex −12.7°, abd +2.2°, twist +0.2° — **dans les bornes, excès nul** ;
- coût total en phi=0 : **0.000** (excès poignet 0 + coût de rotation 0 + 4 × excès épaule 0) ;
- `JointLimits` ne refuse **aucun poignet** sur cette pose (les seuls refus : hanche/cheville de la jambe
  gauche et adduction des MCP — doigts joints).

Or `LimbTurn.search` (`LimbTurn.gd:74-94`) et `LimbTurn.descend` (`:43-69`) **rendent 0.0 immédiatement dès que
`cost(0) ≤ 1e-6`** — « 0 wins outright when it costs nothing, which is every frame of a plausible pose »
(`LimbTurn.gd:72-73`). L'orientation demandée tient **entièrement dans le budget à rotation nulle** : le roulis
avant-bras prend 85° (saturation), le poignet absorbe le reste sans excès. Il n'y a aucun excès que la rotation
globale aurait à soulager — la recherche rend donc 0, et `last_turn_deg` reste à sa remise à zéro. Même une
recherche complète choisirait ≈ 0 : les points de grille ±30° coûtent 1.5 (coût de rotation pur), ±60° → 3.0,
±90° → 4.5 ; au-delà, excès de poignet et d'épaule apparaissent (tableau ci-dessous).

Tableau de coût mesuré (sonde, entrées réelles de HandOrient, fonction réplique de `HandOrient.gd:123-141`) :

| phi (°) | coût | need (°) | roll (°) | poignet f/a/t (°) | excès f/a/t | excès épaule |
|---|---|---|---|---|---|---|
| −90 | 50.621 | 175.7 | 85.0 | 2.3 / 12.7 / 91.1 | 0 / 0 / 46.12 | 0 |
| −60 | 18.914 | 145.7 | 85.0 | −4.5 / 12.1 / 60.9 | 0 / 0 / 15.91 | 0 |
| −30 | 1.500 | 115.7 | 85.0 | −9.9 / 8.2 / 30.6 | 0 / 0 / 0 | 0 |
| **0** | **0.000** | **85.7** | **85.0** | **−12.7 / 2.2 / 0.2** | **0 / 0 / 0** | **0** |
| +30 | 1.500 | 55.7 | 55.7 | −12.7 / 2.1 / −0.5 | 0 / 0 / 0 | 0 |
| +60 | 3.000 | 25.7 | 25.7 | −12.7 / 2.1 / −0.5 | 0 / 0 / 0 | 0 |
| +90 | 4.500 | −13.9 | −13.9 | −12.7 / 2.1 / −0.5 | 0 / 0 / 0 | 0 |
| +120 | 126.000 | −34.3 | −34.3 | −12.7 / 2.1 / −0.5 | 0 / 0 / 0 | 30.00 |

**4. Quand la demande dépasse le budget, le tour bouge — ou pas, selon la nature de l'excès.** Deux variantes
mesurées (mêmes corps, orientation de main surexigée dans le cadre de la figure) :

- **Variante « twist »** (paume roulée de 55° autour de l'axe des doigts, demande de roulis *apaisée* à 30°) :
  `cost(0)=0.000`, `last_turn_deg=0.0`, roulis 30.0° **non saturé**, zéro excès. Turn = 0 encore, parce que
  phi=0 coûte zéro.
- **Variante « swing »** (point direction incliné de 45° autour de la normale de paume — excès d'*abduction* du
  poignet) : `cost(0)=20.874` (excès abd 20.87°), `search` choisit **phi = −48.75°**, le roulis re-sature à
  85.0°, et le poignet refuse encore ≈ 8° (« radial deviation 27°, past 20° ; rolled toward the little finger
  46°, past 45° »). La rotation autour de la ligne épaule→poignet **ne peut pas entièrement** rattraper un désalignement
  de type balancier (flex/abd) : elle ne réduit que le roulis autour de cette ligne (~1:1), et rien d'autre ; chaque phi
  non nul paie de toute façon `TURN_COST_PER_DEG` et éventuellement `ROOT_WEIGHT ×` excès d'épaule.

**5. `local_search` / `LimbTurn.descend`.** En interpolation entre deux poses, `PoseBlend` passe
`local_search=true` via `Limb.set_blending` (`Limb.gd:132-134` ; `HandOrient.gd:43-45`) : la recherche devient
`descend` — minimum local **le plus proche de 0**, pas de 7.5°, plafonné à `DESCEND_LIMIT = 45°` dans chaque
sens (`LimbTurn.gd:40-69`), même retour anticipé à 0 si `cost(0) ≤ 1e-6`. But : que le coude ne saute pas
d'un minimum à l'autre entre deux keyframes (`LimbTurn.gd:29-39`). Mesuré sur la variante « swing » :
`descend` rend **0.0** (aucune descente dans le premier pas de 7.5°) alors que la recherche globale trouve
−48.75° ; en frame clé c'est la recherche globale qui écrit `last_turn_deg`.

**6. Sur le chiffre de 12.9°.** La note de session non commitée (`docs/engine-notes.md`, « Pose-authoring
gotchas », déc. 2026 : « the forearm twist pins at 85 deg, the limb turn stays 0, and the wrist keeps a 12.9 deg
excess whatever is asked ») vient de variantes d'orientation autres que le JSON déposé. **Avec le technique
commité, la frappe coûte exactement zéro** : aucun excès de poignet, aucun refus de poignet, turn = 0 par
retour anticipé. Le mécanisme qui maintiendrait turn à 0 *malgré* un excès non nul est le même : phi=0 reste le
minimum du coût (rotation inutile ou impossible à réduire + coût de rotation 0.05°/degré + épaule 4×).

**7. Fait connexe mesuré : le solve IK réécrit l'avant-bras chaque frame.** Avant-bras pré-passe = twist 0.00
à chaque frame alors que HandOrient écrit +85° de roulis à chaque frame (`last_middle_twist_deg=85.0`) : le
roulis de HandOrient **n'accumule pas** entre les frames — `TwoBoneIK3D` (root + middle) repart de zéro à
chaque passe (`Limb.gd:54-63`). Conséquence pour tout contournement : un roulis manuel posé hors frame
(`LimbTurn.set_world_basis` sur `LowerArm`) est écrasé au solve suivant — la note de session le confirme
(« 80 deg off after settle ») ; le hack `align_wrist` du répertoire de travail (`TechniqueScript.gd:519-543`,
non commité) heurte de front contre ce fait.

---

## (b) Bornes exactes du catalogue (tenues par `JointLimits`, dernier modificateur, `CharacterRig.gd:162-165`)

Le catalogue est `Joints.gd` ; `JointLimits` applique `Joints.clamp_angles` os par os, parents d'abord
(`JointLimits.gd:42-58`, ordre `Joints.gd:162-177`), et enregistre ce qu'il refuse au-delà de 0.5°
(`JointLimits.gd:18, 50-59`). Valeurs mesurées à l'exécution (`rig.joints.specs[...]`) :

| os | articulation | flexion | abduction | twist |
|---|---|---|---|---|
| `RightHand` | poignet (condyloïde, porte « wrist ») | **[−70, 80]** main ouverte ; avec curl c∈[0,1] : **[−70·(1−0.35c), 80·(1−0.375c)]** → poing fermé [−45.5, 50] | **[−20, 30]** (radial 20 / ulnaire 30) | **[−45, 45]** |
| `RightLowerArm` | coude (charnière) | [−5, 155] | [−8, 8] (angle de portance) | **[−80, 85]** |
| `RightUpperArm` | épaule (ballon, porte « shoulder ») | [−60, 180] | [−45, 180], porte : adduction limitée tant que le bras n'est pas levé (`raised=clamp(flex/60)`, `abd_min = −(10 + 35·raised)`) | [−90, 90] |

Références : poignet `Joints.gd:101-108` + porte `Joints.gd:303-305` ; épaule `Joints.gd:84-87` + porte
`Joints.gd:313-315` ; coude `Joints.gd:91-97`. Le curl est la moyenne des quatre MCP / 90°
(`JointLimits.gd:63-73`), lu **avant** d'évaluer le poignet (`JointLimits.gd:39-41`) ; HandOrient note le
poignet avec le même curl (`HandOrient.gd:118-120`). Mesure à la frappe : curl = 0.041 → plage de flexion en
force [−68.99, 78.76] (poignet presque ouvert).

Note sur le signe du twist avant-bras : la plage est `[−85, 80]` ou `[−80, 85]` selon le signe de pronation lu
sur la paume à la construction (`Joints.gd:93-97`, `Joints.gd:246-251`) ; mesuré ici `[-80, 85]`, noms
« pronation » (−80) / « supination » (+85). La saturation de 85° de la frappe est donc le bord **supination**.
Le commentaire de `Joints.gd:98-100` rappelle pourquoi le poignet a ±45 de roulis alors qu'un vrai poignet en
a peu : « The bone's roll is really the forearm's (HandOrient hands the hand 30 % of it), which is why a wrist
here may roll further than a real one » — le ±45 du poignet est un budget majoré, pas l'amplitude anatomique.

---

## (c) Comment le coût arbitre entre articulations

`outcome(phi)` (`HandOrient.gd:123-141`) évalue, pour un phi donné : rotation de tout le membre autour de la
ligne épaule→poignet, roulis maximal de l'avant-bras dans ses bornes (`LimbTurn.roll_within`,
`LimbTurn.gd:123-141` — fraction linéaire par angle), puis angles du poignet restant. Le coût, pour un bras :

```
cost(phi) = excès_poignet(phi)  +  TURN_COST_PER_DEG × |phi|  +  ROOT_WEIGHT × excès_épaule(phi)
```

- **Excès du poignet : 1.0 par degré**, somme des trois excès flex+abd+twist (`LimbTurn.excess`,
  `LimbTurn.gd:101-103`), noté **avec la plage du poing** (`end_ctx` curl, `HandOrient.gd:118-120, 135`) —
  sans le contexte, un poignet de poing « semble libre » à 70° d'extension et le bras cesse de tourner 20°
  trop tôt (`HandOrient.gd:115-117`, `docs/joints.md:118-121`).
- **Coût de rotation : 0.05 par degré** (`TURN_COST_PER_DEG`, `LimbTurn.gd:24-26` ; appliqué `HandOrient.gd:135`).
  Entre deux tours qui satisfont toutes les articulations, le plus petit gagne : le coude reste où le pole l'a
  steeré.
- **Épaule (root) : 4.0 par degré d'excès** (`ROOT_WEIGHT`, `HandOrient.gd:31-32`, terme ajouté
  `HandOrient.gd:139-140`) — l'épaule hors plage coûte quatre fois le poignet hors plage. Terme présent
  seulement si `root_spec` non vide.
- **Roulis avant-bras : gratuit dans ses bornes.** `roll_within` donne autant que le twist du coude le permet
  (aucun terme de coût) ; il est dépensé **avant** que le poignet ne soit noté. C'est « pronation is the cheap
  one » (`HandOrient.gd:33-37`).
- Jambes (`is_arm=false`) : excès **abd + twist seulement** (pas de flexion — le genou plie déjà) +
  `LEG_TURN_COST_PER_DEG = 0.15`/degré (`HandOrient.gd:40, 136-138`).
- Formes de recherche : `search` = grille globale −150…+150 par pas de 30° puis 4 raffinements par demiures
  (`LimbTurn.gd:22-23, 74-94`) ; `descend` = descente depuis 0 par pas de 7.5°, ≤ ±45°, raffinements par
  demiures (`LimbTurn.gd:40-69`). Les deux : retour anticipé 0 si `cost(0) ≤ 1e-6`.

Arithmétique du dilemme : tourner de |phi| degrés doit faire baisser (excès poignet + 4 × excès épaule) de
plus que 0.05 × |phi|. Mesuré : l'excès d'épaule n'apparaît qu'au-delà de |phi| ≈ 90–120° (rex 26–90°), donc
sous ce seuil le seul frein au tour est son coût de 0.05°/degré — et phi=0 gagne quand même parce que
`cost(0)=0` (sortie anticipée) ou parce que la rotation ne réduit pas l'excès (cas de balancier, §a.4).

Après le choix de phi, HandOrient écrit le bras (`HandOrient.gd:146-153`), puis écrit la rotation **locale** du
poignet pour atteindre l'orientation demandée y compris au-delà de ses bornes (`HandOrient.gd:84-86`) — c'est
`JointLimits`, plus tard dans la pile, qui ramène dans les plages ; la main manque alors son orientation
« exactly the excess » (`HandOrient.gd:17-19`, `docs/joints.md:122-123`).

---

## (d) Leviers d'engine existants pour laisser un roulis-poignet-neutre

1. **`twist_share`** (`HandOrient.gd:28-30`, export, défaut 0.7) : part de roulis donnée au os médian **quand
   il n'y a pas de catalogue d'articulations** (`HandOrient.gd:77-83`). Avec catalogue — le cas du rig — il est
   **inerte** : le roulis de l'avant-bras est entièrement celui de `roll_within` (bornes du coude). Aucun export
   ne donne au poignet (ou à l'avant-bras) plus de roulis qu'il n'en a.
2. **Constantes non exportées** (modification de code requise) : `ROOT_WEIGHT=4.0` (`HandOrient.gd:32`),
   `TURN_COST_PER_DEG=0.05` (`LimbTurn.gd:26`), `LEG_TURN_COST_PER_DEG=0.15` (`HandOrient.gd:40`),
   `COARSE_STEP=30`, `REFINE_STEPS=4` (`LimbTurn.gd:22-23`), `DESCEND_LIMIT=45` (`LimbTurn.gd:40`).
3. **`local_search`** (`HandOrient.gd:43-45`) : bascule `search` ↔ `descend` (minimum le plus proche de 0,
   ±45°) ; posé par `PoseBlend`/`Limb.set_blending` (`Limb.gd:132-134`).
4. **`Limb.orient_to_target` / `set_orient_to_target` / `set_orient_weight`** (`Limb.gd:27-31, 139-147`) :
   HandOrient s'active seulement en IK **et** orient_to_target (`Limb.gd:85-93`) ; `set_orient_weight` radoucit
   l'influence (0..1). Désactivé, la main garde l'orientation que la chaîne produit (poignet libre mais aucune
   orientation imposée).
5. **`JointLimits.enabled`** (`JointLimits.gd:22`) : désactivé, le squelette montre ce qui a été demandé (les
   contrôles mesurent alors l'excès au lieu de le tenir — `JointLimits.gd:14`).
6. **Ordre des étapes** : ordre des enfants = ordre d'exécution (`CharacterRig.gd:136-137`) : ShoulderGirdle,
   FingerCurl, puis par membre IK → TwistFollow → HandOrient (ArmBridge entre les deux bras), `JointLimits`
   en dernier (`CharacterRig.gd:138-165`) ; `put_arm_first` réordonne quel bras solve en premier
   (`CharacterRig.gd:168-174`). TwistFollow tourne l'humérus **avant** HandOrient (`TwistFollow.gd:41-75`) et a
   sa propre recherche LimbTurn coût-épaule-seule (`TwistFollow.gd:81-99`) ; à la frappe mesurée il ne tourne
   pas (`last_twist_deg=0`).
7. **Fait structurel mesuré (sonde)** : `TwoBoneIK3D` réécrit root+middle à chaque frame (avant-bras pré-passe
   twist 0.00 en permanence). Tout roulis écrit **après** le solve et hors de la frame — `set_world_basis` sur
   `LowerArm`, hack `align_wrist` (`TechniqueScript.gd:519-543`, non commité) — est écrasé au solve suivant.
   Un roulis additionnel ne tient que s'il est **dans** la frame, entre l'IK et `JointLimits` (comme HandOrient),
   ou bien la chaîne est cuite en FK (`Limb.capture_solved_rotations`, `Limb.gd:165-171`).
8. **Les bornes du catalogue sont le plafond** : twist poignet ±45, twist avant-bras [−80, 85], flex poignet
   [−70, 80] (÷ fist) (`Joints.gd:94-108`). Élargir ces bornes ou ajouter un roulis « neutre » au poignet est
   précisément le type de modification d'engine visé par la map #31.
9. **Hors scripts de technique** : `PoseController.set_joint_angles(rig, bone, flex, abd, twist)` pose un
   articulation par ses angles anatomiques, clampé (`PoseController.gd:300-303`, panneau latéral) ;
   `Staging.fit_weapon_hands` roule/skew chaque main **sur une arme** (pas pour une frappe à main ouverte,
   `tests/check_anatomy.gd:26-33`).

---

## Méthode (reproductible)

- Sonde : `probe_handorient_budget.gd` (racine du clone, non commité), `godot --headless -s`, Godot 4.6
  stable, projet importé. Technique rejoué avec la dernière phase `save: false` (pas de `_relax`/capture, la
  scène reste dans l'état de frappe) ; variantes par modification de `palm`/`point` dans le dictionnaire de
  move (cadre de la figure, projetées orthogonalement comme `_hand_basis`, `TechniqueScript.gd:434-461`).
- Enregistrement : `SkeletonModifier3D` en lecture seule inséré entre `Twist_RightArm` et `Orient_RightArm`
  (`sk.move_child(rec, limb.twist.get_index() + 1)`) ; la fonction de coût réplique `HandOrient.gd:123-141`
  (y compris le curl `JointLimits._curl` et `Joints.excess` avec contexte).
- Chiffres : 2026-12-29. Sorties de la sonde : `tests/out/probe_handorient/` (non commité).

## Sources

- `src/rig/HandOrient.gd` — doc d'intention :5-19 ; exports :21-38 ; constantes :32, 40 ; `local_search` :43-45 ;
  lecture :51-52 ; remise à zéro :56-57 ; `wanted`/porte sans catalogue :72-86 ; `_through_the_limb` :89-153 ;
  `root_spec` :92 ; retour arrière avant-bras :93-100 ; contexte curl :115-120 ; `outcome` :123-141 ; porte de
  recherche :142-145 ; écriture `last_turn_deg` :146-148 ; roulis :149-153.
- `src/rig/LimbTurn.gd` — constantes :22-26, 40 ; `descend` :43-69 ; `search` :74-94 ; `excess` :101-103 ;
  `angles_of` :107-108 ; `twist_between` :112-117 ; `roll_within` :123-141 ; `set_world_basis` :148-151.
- `src/rig/Joints.gd` — épaule :84-87 ; coude :91-97 ; poignet :101-108 ; convention :20-27 ; `angles`/`rotation`
  :265-286 ; `limits` (portes wrist/knee/mcp/shoulder) :298-316 ; `clamp_angles` :320-327 ; `excess` :331-334 ;
  `_nearest_turn` :374-381 ; signe de pronation :246-251.
- `src/rig/JointLimits.gd` — pile en dernier :1-18 ; passe :30-59 ; `_curl` :63-73 ; `report` :77-87.
- `src/rig/Limb.gd` — rationale orient_to_target :27-31 ; construction IK/Twist/HandOrient :47-82 ; modes :85-93 ;
  `set_blending` :132-134 ; `set_orient_weight`/`set_orient_to_target` :139-147 ; `capture_solved_rotations` :165-171.
- `src/rig/TwistFollow.gd` — twist humérus :41-75 ; recherche coût-épaule-seule :81-99.
- `src/rig/CharacterRig.gd` — chaînes :66-72 ; ordre des modificateurs :136-165 ; `put_arm_first` :168-174.
- `src/posing/TechniqueScript.gd` (répertoire de travail, non commité) — verbe `arm` :471-553 ; `align_wrist`
  :519-543 ; prints HANDORIENT/ALIGN :537-545 ; `_hand_basis` :434-461.
- `docs/joints.md` — tableau des plages :44-64 ; plages à porte :72-83 ; HandOrient dans la limb :103-128 ;
  accesseurs `last_turn_deg` :181-182.
- `docs/engine-notes.md` (non commité) — « Pose-authoring gotchas (session shomen-uchi, dec 2026) » : saturation
  du budget HandOrient, résidu 12.9°, roulis manuel non fiable.
- `assets/characters/mannequin.glb` — hiérarchie `RightShoulder → RightUpperArm → RightLowerArm → RightHand`.