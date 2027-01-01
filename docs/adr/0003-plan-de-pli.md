# ADR 0003 — Le plan de pli est une règle générale, tenue au service, pas une donnée de clé

- État : acceptée (mise au jour par l'implémentation : voir « Décision », faits mesurés)
- Date : 2027-01-01
- Portée : `src/rig/ElbowPlane.gd` (nouveau), `src/rig/CharacterRig.gd`, `src/rig/Limb.gd`,
  `src/rig/TwistFollow.gd`, `src/data/PoseFile.gd`, `tools/export_viewer.gd`, `tests/test_elbow_plane.gd`

## Contexte

Le catalogue dit charnière (`Joints.gd:91-97`) mais le solveur, un `TwoBoneIK3D`, ne le lit jamais :
il oriente le bras vers un point de pôle et ne tord jamais l'os. Le plan de pli — l'azimut du pli
autour de l'axe de l'humérus, le côté où pointe le coude — n'était une coordonnée nulle part : six
appelants ré-dérivaient un point de pôle chaque frame, les clés cuisinaient le quat résolu complet,
twist libre compris (`PoseFile.capture_baked`), et le contrôle du build ne demandait que « même côté
ou côté opposé » (`Anatomy.gd:169-173`) : un coude à 35-67° au-dessus de l'horizontale passait tout.
Symptôme mesuré sur `shomen_uchi_attaque_seule` : twist libre +267° pendant la montée, coude vers le
haut entre t=0.6 et t=0.8. L'ADR 0002 avait délibérément laissé la direction du coude hors du
vocabulaire de vérification.

L'implémentation a mesuré trois faits qui ont dessiné la décision finale :

1. **Le « bas » du domaine est un cône d'élévation, pas un alignement azimutal.** Aux endpoints
   validés le coude bowe bas-extérieur (50-85° d'azimut hors du bas strict en garde) : pinner
   l'alignement au bas strict aurait changé la silhouette validée. Le symptôme signalé était une
   élévation (coude 35-67° au-dessus de l'horizontale), pas un azimut.
2. **Le côté du pôle de `TwoBoneIK3D` n'est pas une promesse que le solve tient.** Mesuré à la
   main d'armement : pôle bas → coude +45.7° vers le haut, pôle haut → +17.9°. Aucune écriture de
   pôle ne garantit le côté ; un pôle hors de la corde plie en plus une chaîne authorée droite
   (artefact mesuré : 21° de pli sur le bras offert en garde).
3. **Le contact validé est couplé au twist libre du solve.** Faire tourner une clé autour de la
   corde épaule-poignet pour imposer le cône fait tourner le monde de la main (l'arête du
   tranchant) : le contrôle « expect contact » dérive dès qu'on touche au roll des clés ou au
   pôle live. Le roll authoré des clés est donc la référence du carry, pas une donnée à corriger.

## Décision

Un module unique, `src/rig/ElbowPlane.gd`, possède le plan de pli comme contrainte ; la contrainte
est tenue **au service**, là où la vérité servie est écrite.

- **La règle est un cône d'élévation, général et hérité.** Défaut de domaine : le pli bowe vers le
  bas, c'est-à-dire son élévation reste au ou sous `FLOOR_ELEV_DEG = -20°` pour tout membre bras de
  tout mouvement ; l'azimut suit la continuité authorée (mémoire `plane_azimuths` en espace figure,
  donc continue entre les seeks). Une technique remplace la règle par le verbe `elbow toward`.
- **Le pôle vise sous le cône.** `POLE_FLOOR_ELEV_DEG = -45°` : le solve arrive avec jusqu'à ~40° de
  retard sur son pôle ; un pôle au plancher leave le pli au-dessus. Une chaîne authorée droite (pli
  < 8°) reçoit le pôle sur la corde : le solve garde la droiture authorée au lieu d'inventer un pli.
- **Le cône est tenu au service.** Le post-pass de l'export tourne le bras upper+forearm autour de la
  corde épaule-poignet (`roll_delta`) jusqu'à ce que le pli servi respecte le cône (ou le plus bas
  atteignable quand la corde est trop raide). Le poignet est sur l'axe et ne bouge pas ; le hand
  garde son local au forearm, donc le carry survit. L'exit code de l'export porte le predicate :
  l'excès du pli servi sur sa borne > 0.5° fait échouer le build.
- **Les clés gardent leur roll authoré comme référence du carry.** Le chargeur ignore le champ pôle
  des bras (donnée morte) ; les quaternions des clés ne sont pas re-rolés : le contact validé et la
  rigidité du poignet y sont couplés (fait 3). Le cône est une contrainte de service, pas une
  donnée de clé : c'est l'amendement apporté à la version première de cet ADR par les faits mesurés.
- **La règle générale habite le solve, pas le service.** Le mainteneur nomme le défaut et la
  règle : pendant la montée, le pli se replie vers l'intérieur et l'avant-bras pointe vers
  l'extérieur — pas humain ; la montée du coude en gardant la verticalité est la plus naturelle
  qui soit. Le pli inward se renforcait tout seul : le pôle était steeré par le coude déjà
  résolu. `Limb.apply_vertical_pole` écrit chaque frame, en dernier après tous les chemins de
  blend et de steer, un pôle dans le plan vertical de la corde épaule–poignet (côté opposé au
  pli voulu : sémantique du pôle mesurée inversée chez Godot). Corde verticale (bras pendante) :
  cas dégénéré, la mémoire azimutale authorée garde le côté. Aucune règle par pose : héritée.
- **La verticalité servie n'est pas encore tenue : mesurée et déclarée.** Predicate étendu d'une
  déviation verticale : 126.6° sur les frames de montée (t≈0.47–0.70) — le coude servi quitte le
  plan vertical vers l'avant-extérieur. Mécanisme tracé, correction pas encore posée : aucune
  nouvelle contrainte tant que l'œil du mainteneur n'a pas jugé l'état servi.
- **Le cône latéral dos a été essayé et reverté d'après l'œil du mainteneur.** Sur corde raide
  (|corde·haut| ≥ 0.5) le plan du pli est presque horizontal et l'élévation dégénère ; le cône
  latéral (quadrant dos-extérieur, `side_cone_err_deg`) a remplacé le cône d'élévation sur ces
  frames, avec la garde azimutale levée : l'œil a jugé le résultat pire — le roll de la montée
  s'est mis à balayer latéralement (jusqu'à 75°) au lieu de descendre le coude. Reverté vers le
  cône d'élévation gardé partout (d8adb74). L'alignement littéral à la règle avait déjà été mesuré
  et rejeté : la silhouette validée de la garde s'en écarte de 62.8°. La mesure de la corde raide
  reste ouverte : aucune des deux propositions n'a passé le jugement de l'œil.
- **TwistFollow reste hinge-agnostic pour les bras.** Aucun branchement bras : l'alignement de pli
  original (gate 5°) sert toutes les chaînes ; la recherche de plage d'épaule (LimbTurn) reste.
  Une correction dans un pass de modification se compose sur des global poses périmés et entre en
  conflit avec le roll-follow : le cône n'a pas sa place là (fait 2).
- **Portée : bras seulement.** Le module est hinge-agnostic en interne ; `body_pole` et
  `steered_pole` restent pour les jambes jusqu'à ce que le genou adopte le module ;
  `_knees_over_toes` reste tel quel jusque-là.

Cet ADR amende la portée de l'ADR 0002 : le vocabulaire de vérification gagne le plan de pli.

## Conséquences

- Le fichier de pose ne porte plus de vérité de plan côté pôle ; il garde le roll authoré comme
  référence du carry. Les vieux fichiers restent lisibles.
- Le predicate attrape ce que l'œil voit, sur le bin servi : une élévation du pli hors de sa borne
  fait échouer l'export au lieu de passer comme aujourd'hui (mesure : excès 0.00° sur les 70 frames
  × 4 bras de `shomen_uchi_attaque_seule`).
- Le solveur live (éditeur de poses, gizmo) garde le roll authoré des clés : le cône n'y est pas
  imposé ; la galerie et la vidéo servie, oui.
- Le plan de pli du genou reste un patch (`_knees_over_toes`) jusqu'à ce que le genou adopte le
  module ; le nom `ElbowPlane` reste honnête pour le périmètre de cette deepen.