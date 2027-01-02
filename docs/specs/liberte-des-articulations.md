# Spec de liberté des articulations — kamae

Statut : **brouillon v0, specs d'abord**. Aucun mouvement ne sera produit ni servi avant que
ces specs soient validées par le mainteneur, articulation par articulation. Le détricotage de
kamae (solveur, pôle, TwistFollow, carry, hold d'export, gardes) ne se décidera qu'après cette
validation ; il découlera d'ici, pas l'inverse.

## Principe de conception (codebase-design)

Cette spec est **l'interface du module Liberté** : ce que tout appelant (engine, authoring,
tests) doit savoir pour commander une articulation correctement. L'implémentation (le moteur
qui applique les commandes) est cachée derrière ; elle ne doit rien inventer. Test de
suppression : si on retire ce module, les contraintes réapparaissent éparpillées dans le
solveur, le pôle, le twist et le hold — c'est exactement le défaut mesuré de la série
« contraintes » (ADR 0003, 0004). La spec est donc la **source de vérité unique** par
articulation : une seule locality, un seul endroit où la liberté se lit et se teste.

Profondeur visée : une interface petite par articulation (axes commandés, plage, invariants,
ordre dans la chaîne) derrière une implémentation qui sait appliquer, borner et vérifier.

## Gabarit par articulation

Pour chaque articulation :

- **Os du rig** : le(s) os(s) Skeletal3D concernés.
- **DDL commandés** : les degrés de liberté authorés, dans le repère de la chaîne
  articulaire (repère du parent), avec le sens de chaque axe.
- **Ordre dans la chaîne** : la position de la commande dans l'ordre épaule → coude →
  avant-bras → poignet → main (mainteneur, 2026-01-01).
- **Plage** : bornes par articulation, et par phase si la plage dépend de la phase.
- **Invariants** : ce qui ne doit jamais bouger, ou ne jamais faire (défauts validés à l'œil).
- **Source** : mot du mainteneur (verbatim + date) ou fait mesuré (outil + valeur).
- **À trancher** : questions ouvertes au mainteneur.

## Chaîne du bras

### Épaule (clavicule + humérus)

- Os du rig : `RightShoulder` / `LeftShoulder` (clavicule), `RightUpperArm` / `LeftUpperArm`.
- DDL commandés : rotation du haut du bras dans le repère du torse — élévation, azimuth
  (horizontal), rotation axiale. À confirmer : la clavicule est-elle commandée, ou suit-elle ?
- Ordre dans la chaîne : 1.
- Plage : à trancher par phase (garde, armement/montée, frappe).
- Invariants : aucun validé à ce jour au-delà de la cohérence de chaîne.
- Source : ordre de commande (mainteneur, 2026-01-01) ; rien de mesuré sur la plage.
- À trancher : clavicule commandée ou suivante ? Plages d'élévation/azimuth par phase ?

### Coude (charnière)

- Os du rig : `RightLowerArm` / `LeftLowerArm` (flexion).
- DDL commandés : flexion de la charnière, 1 DDL, dans le repère du haut du bras.
- Ordre dans la chaîne : 2.
- Plage : flexion 0 (bras tendu) à ~150° (à confirmer) ; la mesure servie montre ~90–100° à
  l'armement.
- Invariants validés :
  - le coude ne se replie **jamais vers l'intérieur** : « le coude est plié à l'horizontale
    vers l'intérieur (l'avant bras pointe vers l'extérieur) ce qui n'est même pas humain »
    (mainteneur, 2026-01-01) ;
  - sur corde raide (bras pendante, bras au-dessus), le pli reste dans le **plan vertical** de
    la corde épaule–poignet : « la montée du coude en gardant la verticalité est la plus
    naturelle qui soit » (mainteneur, 2026-01-01) ; mesuré : déviation verticale 0.0° aux
    trois frame clés dans l'état authoré (bin `bc0ac3ca`).
- Source : mainteneur 2026-01-01 (verbatim ci-dessus) ; mesure predicate d'export.
- À trancher : plage de flexion max ; la règle de direction du pli sur corde douce (cône
  d'élévation mesuré, ou verticalité partout maintenant ?).

### Avant-bras (radioulnaire / torsion)

- Os du rig : `RightLowerArm` / `LeftLowerArm` (torsion autour de l'axe de l'os).
- DDL commandés : 1 DDL de torsion (pronation/supination).
- Ordre dans la chaîne : 3.
- Plage : à trancher ; la garde mesurée de la série posait ≤ 90° de spin osseux (choix
  d'ingénierie, pas validation domaniale).
- Invariants : aucun validé.
- Source : garde TWIST_MAX_DEG (ingénierie, à re-valider ou remplacer).
- À trancher : borne de torsion dans les deux sens, par phase ou globale ?

### Poignet

- Os du rig : `RightHand` / `LeftHand` (le rig n'a pas d'os poignet distinct : flexion du
  poignet et orientation de la main partagent ce seul os).
- DDL commandés : à trancher (flexion/extension, abduction/adduction ?).
- Ordre dans la chaîne : 4.
- Plage : à trancher.
- Invariants : la rigidité « poignet immobile start-to-end » est **abrogée** par le
  mainteneur (2026-01-02) : « La main cède, elle ne reste pas dans la verticalité. » La locale
  de main n'est plus un carry rigide ; c'est une commande authorée.
- Source : mainteneur 2026-01-02 (verbatim).
- À trancher : DDL et plage du poignet par phase, maintenant que le carry rigide est cédé.

### Main

- Os du rig : `RightHand` / `LeftHand`.
- DDL commandés : orientation monde de la main, spec par phase (voir invariants).
- Ordre dans la chaîne : 5.
- Invariants validés :
  - main droite, spec monde (mainteneur, 2026-01-01/02) : garde = tranchant vers l'arrière,
    paume vers l'intérieur ; montée = tranchant en bas, paume dirigée à l'horizontale vers
    l'intérieur, bout des doigts vers l'avant ; frappe = tranchant vers l'avant, paume vers
    l'intérieur. Rôles des os résolus empiriquement du servi validé : paume = +X de la main,
    tranchant (ulnaire) = −Z, doigts = +Y ;
  - main gauche : « reste à sa place, elle ne bouge pas par rapport au corps pendant
    l'attaque » (mainteneur, 2026-01-02) — immobile par rapport au torse ;
  - tranchant validé à la frappe : vers l'avant, paume vers l'intérieur (probe
    `probe_arm_cut.gd`, VERDICT PASS sur l'état authoré).
- Source : mainteneur 2026-01-01/02 (verbatim) ; probe.
- À trancher : main gauche immobile au monde ou au torse (le torse bouge-t-il pendant
  l'attaque ?) ; doigts : fermés ouverts par phase ?

## Autres articulations (valeurs par défaut ouvertes)

Ces articulations ne sont pas encore spécifiées ; valeurs par défaut proposées, à trancher une
par une. Rien ne sera bougé là-dessus avant validation.

- **Colonne / bassin** (`Spine`, `UpperChest`, `Chest`, `Hips`) : 3 DDL chacun par défaut
  (flexion, latéral, axial) ; plage à trancher. Invariant proposé : le bassin mène le bras
  porteur (carry lagrangien cédé pour la main, mais le tronc mène).
- **Hanches** (`RightUpperLeg` etc.) : 3 DDL (ball) par défaut ; plage à trancher.
- **Genoux** (`RightLowerLeg` etc.) : charnière 1 DDL, direction vers l'arrière proposed ;
  invariant proposé : pas d'hyperextension.
- **Chevilles** (`RightFoot` etc.) : 2 DDL (flexion, inversion/éversion) par défaut.
- **Cou / tête** (`Neck`, `Head`) : 2 DDL (flexion, rotation) par défaut.
- **Mains / doigts** : doigts fermés à la garde (mesure METRIC : fingers 0.0 à la garde) ;
  ouverture à trancher par phase.

## Source des faits validés

| Fait | Source |
|---|---|
| Ordre de commande épaule→coude→avant-bras→poignet→main | mainteneur, 2026-01-01 (verbatim) |
| Coude jamais vers l'intérieur | mainteneur, 2026-01-01 (verbatim) |
| Verticalité du coude sur corde raide | mainteneur, 2026-01-01 (verbatim) ; mesure 0.0° aux clés |
| Spec monde main droite par phase | mainteneur, 2026-01-01/02 (verbatim) |
| Main gauche immobile pendant l'attaque | mainteneur, 2026-01-02 (verbatim) |
| Carry rigide abrogé (« la main cède ») | mainteneur, 2026-01-02 (verbatim) |
| Tranchant/paume de frappe validés | probe `probe_arm_cut.gd`, VERDICT PASS, bin `bc0ac3ca` |
| Rôles des os de main | mesure empirique depuis le servi validé (2026-01-02) |

## Procédure de validation

1. Le mainteneur tranche les « À trancher », articulation par articulation (ordre proposé :
   chaîne du bras d'abord, puis tronc, puis jambes, puis doigts).
2. Chaque tranche est portée ici (verbatim + date) avant tout code.
3. Une fois la spec complète et validée, le détricotage s'écrit d'ici : le moteur lit la spec,
   n'invente rien ; les contraintes éparpillées (solveur, pôle, twist, carry, hold, gardes)
   sont supprimées une par une, chaque suppression testée contre la spec.