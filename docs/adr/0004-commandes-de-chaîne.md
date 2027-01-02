# 0004 — Commandes explicites de chaîne articulaire, main cédante

Date : 2026-01-02. Statut : accepté (mainteneur), modélisation non validée à l'œil.

## Contexte

Le solveur (TwoBoneIK + pôle + twist + carry + hold) inventait le mouvement entre l'épaule et
la main ; chaque contrainte ajoutée (cônes, gardes, pôle vertical) déplaçait le défaut au lieu
de le retirer. Le mainteneur a tranché : « on commande l'épaule, le coude, l'avant bras, le
poignet et la main dans cet ordre avec des ordres explicites, pas besoin de solveur qui invente
les mouvements entre l'épaule et la main » ; puis, sur le tradeoff géométrique mesuré
(authoring main-d'abord à carry rigide : 0.369 m de glissement imposé à l'armement, 0.215 m à la
frappe) : « La main cède, elle ne reste pas dans la verticalité. »

## Décision

1. **Les clés portent les commandes.** Chaque clé de pose porte les quaternions locaux par os =
   les commandes ordonnées épaule→coude→avant-bras→poignet→main dans le repère de chaque
   articulation. Le playback est FK pur (`fk_only`) ; le solveur, le pôle, TwistFollow, le carry
   en post-passe et le hold d'export sont retirés du chemin vivant.
2. **La main cède.** La locale de main n'est plus un carry rigide : c'est une commande authorée
   par frame clé. La rigidité du poignet start-to-end est abrogée par cette décision.
3. **Le coude prend la verticalité au solve d'authoring.** À chaque frame clé, le coude est
   commandé dans le plan vertical de la corde épaule–poignet (deux maillons en forme fermée,
   longueurs et poignet fixes) : déviation verticale 0.0° aux trois clés (garde, armement,
   frappe). Entre les clés : slerp des commandes ; déviation rapportée 18.8°.
4. **Spec monde de la main droite** (mainteneur) : garde = tranchant arrière, paume intérieure ;
   montée = tranchant bas, paume intérieure horizontale, doigts vers l'avant ; frappe = tranchant
   avant, paume intérieure. Rôles des os résolus empiriquement depuis le servi validé :
   paume = +X main, tranchant (ulnaire) = −Z main, doigts = +Y main.
5. **Main gauche et tori intouchés** : la main gauche reste à sa place par rapport au corps ;
   tori reçoit, son bras n'est pas authoré.

## Conséquences mesurées

- Predicate d'export : balayage azimutal 0.0/50°, spin 0.0/90°, excès d'élévation −4.31° (le
  pli reste sous le plancher), déviation verticale entre clés 18.8° (rapportée, non masquée).
- Probe `probe_arm_cut.gd` : VERDICT PASS (tranchant et paume de fin conformes à la spec).
- Bin galerie `bc0ac3ca…` = bin servi ; rien en ligne tant que la modélisation n'est pas validée.
- Le build `technique.sh` regénère les clés depuis le solveur : l'orchestration du build doit
  inclure la congélation (P2) et l'authoring (P3) pour être reproductible. Chantier ouvert.

## Alternatives rejetées (mesurées)

- Alignement littéral à la règle sur corde raide : la silhouette validée de la garde s'en écarte
  de 62.8°.
- Cône latéral dos (quadrant dos-extérieur, garde azimutale levée) : jugé pire par l'œil
  (le roll de la montée balaie latéralement jusqu'à 75° au lieu de descendre le coude).
- Authoring main-d'abord à carry rigide : système sur-déterminé (glissement 0.369/0.215 m).
- Compensation de torsion après repositionnement du coude : structurellement incapable de
  réconcilier direction d'avant-bras imposée par le coude et orientation monde de la main.
