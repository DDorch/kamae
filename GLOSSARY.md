# Kamae

Moteur de pose et de filmage des mouvements d'aïkido : il pose les figures (tori, uke), solves les membres, capture les clés de pose et sert le mouvement filmé.

## Language

**Plan de pli** (*fold plane*):
La direction dans laquelle le pli d'une charnière bowe autour de l'axe de l'os proche — pour le coude, le côté où pointe le coude. C'est une coordonnée du modèle d'articulations, pas un point de pôle. Le défaut de domaine du mouvement : le plan de pli du coude bowe vers le bas — un cône d'élévation (le pli reste sous −20°), l'azimut suivant la continuité authorée ; une technique peut le remplacer par un override. La règle est générale : elle appartient au domaine et aux techniques, et elle est tenue au service — le bin servi, pas le solveur live, porte la contrainte ; les clés gardent leur roll authoré comme référence du carry.
_Avoid_: direction du coude (dit le côté, pas le plan), pôle (est un point dérivé, pas la règle)