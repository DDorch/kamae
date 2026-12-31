# ADR 0002 — Les repères de surface appartiennent à un module unique

- État : acceptée
- Date : 2026-12-31
- Portée : `src/rig/Landmarks.gd`, `src/rig/Ukemi.gd`, `src/rig/CharacterRig.gd`, `src/posing/TechniqueScript.gd`, `tests/check_landmarks.gd`, `tests/probe_arm_cut.gd`

## Contexte

Chaque couche du moteur nommait une position comme une origine d'os et approximait la surface avec un
offset au repère de la figure : l'expect de contact visait l'origine de la tête plus `[0, 0.1, 0]`,
le grounding des chutes gardait sa propre sphère crânienne (`Ukemi.SKULL_CENTRE`), le solveur de
contact une troisième capsule (`ContactSolve`, `Anatomy.RADII["Head"]`). Trois têtes, aucun vocabulaire :
« centre du tranchant » et « haut du front » (GLOSSARY.md) n'existaient nulle part dans le code, et
l'auteur calibrait à l'œil — quatre tours de « je ne vois aucune différence » pour un écart de
deux centimètres. Le catalogue de kamae disait déjà forehead (`docs/attacks.md:88`) ; le code, rien.

## Décision

`src/rig/Landmarks.gd` possède des points de surface nommés dans le vocabulaire du domaine, chacun
rendu `{pos, axis}` en monde :

- `tranchant_center` : milieu du bord ulnaire, reconstruit du palm_box mesuré sur le maillage
  (les axes de la paume ne sont pas orthogonaux : on inverse le repère oblique, on n'additionne
  pas les composantes) ; l'axis est la direction ulnaire, que le prédicat du glossaire (« le
  tranchant reste vers le bas ») lit ;
- `forehead_top` : point de la sphère crânienne au-dessus du sourcil, l'axis étant la normale
  sortante. La sphère crânienne unique vit ici ; `Ukemi` en devient adapteur.

La grammaire d'un point est `<personnage>.<os>.<repère>`, et elle est **réservée à la
vérification** : expect et probes. Les clés d'authoring `to`/`of` gardent les noms d'os
(`docs/technique-scripts.md:221-223` : jamais épingler le poignet pour poser un coup sur une tête) ;
le ciblage par repère attendra le solveur de contact (prochaine décision). Un repère inconnu, un
repère sur le mauvais os, ou un `offset` accompagné d'un repère : échec au parse, pas en pleine
chaîne. La résolution est live depuis la pose courante ; l'authoring fige ce qu'il cible, comme
`carry_local` (ADR 0001).

## Conséquences

- Les probes parlent le domaine : `probe_arm_cut` mesure l'écart tranchant→front (`ENDGAP`) au lieu
  d'une distance au centre de la tête, et demande l'axe de continuation au rig
  (`CharacterRig.continuation_axis`) au lieu d'un vecteur codé en dur.
- `tests/check_landmarks.gd` ancre les repères au rig par des lectures qui ne passent pas par le
  module (os de l'auriculaire, repère propre de la tête) : un repère qui dérive échoue au test, pas
  dans un rendu.
- L'expect de contact shomen devient une phrase du domaine : `uke1.RightHand.tranchant_center` →
  `tori.Head.forehead_top`, max 0.06 ; il lit aujourd'hui 0.216 — la fin de course est mesurée, pas
  devinée, et reste le morceau suivant.
- La capsule de `ContactSolve` garde son modèle tant que le solveur pousse le poignet ; quand le
  solveur portera le bord ulnaire (seam contact), la capsule héritera de la sphère d'ici.