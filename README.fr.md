# Better Partner

*[English version](README.md)*

Un mod gratuit et open source pour GTA VI (version 1.0.2.1, mode histoire hors ligne). Il permet de donner de vrais ordres à ton partenaire, dans une roue qui ressemble à la roue des armes du jeu.

> **Alpha.** Le mod a beaucoup été joué sur un seul PC, avec un VISE légèrement modifié. Avec le VISE 0.9.7 d'origine, chaque ordre du tableau ci-dessous a été vu marcher en jeu, sur le même PC, une ou deux fois chacun. Donner une arme et surveiller des otages n'ont été essayés qu'avec notre VISE modifié. Sauvegarde ta partie avant.

Ce paquet ne contient que le mod : aucun fichier, aucune image et aucun son du jeu, et aucun lien pour les obtenir. Les répliques sont celles du jeu, appelées par leur numéro.

## Ce qu'il faut

- GTA VI version **1.0.2.1**. Sur une autre version, VISE ne démarre pas et le mod ne fait rien.
- [VISE](https://github.com/letilav0/VISE) **0.9.7** avec Luau activé. Son dossier `scripts/lib` sert aussi.
- Une manette, ou le clavier et la souris si ton lanceur les transforme en manette.
- Le jeu en français ou en anglais. Les autres langues n'ont pas été testées : le mod reconnaît certains choix du jeu à leurs mots.

## Installation

1. Fais une copie de ta sauvegarde.
2. Copie tout le contenu du dossier `scripts` dans le dossier `scripts` de VISE, `lib` compris.
3. Facultatif : dans `vise.ini`, sous `[vise]`, mets `max_memory_bytes = 33554432`. La valeur de base a suffi dans notre test ; celle-ci laisse plus de marge.

Pour l'enlever, supprime `better_partner.luau`, les trois `better_partner_*.png` et `lib/partner_*.luau`.

## Utilisation

**Reste appuyé sur la flèche droite**, comme d'habitude. Vise avec le stick droit et relâche, ou appuie sur le bouton affiché. LT et RT passent d'un ordre à l'autre au même endroit. Stick au milieu : rien ne se passe.

| Ordre | Ce que fait ton partenaire |
| --- | --- |
| Prends le butin | Prend un sac, casse les vitrines, vide le magasin où tu es, puis revient. Ne déverrouille jamais une porte, un coffre ou une caisse. |
| Range les sacs | Met les sacs dans le coffre de ta voiture. |
| Amène ma voiture | Va chercher ta voiture et te l'amène. |
| Commande ma voiture | La commande sur Scooter Bros et te l'amène. Seulement avec l'abonnement premium et une livraison restante. |
| Suis-moi en voiture | Tu choisis une voiture, ton partenaire la prend et reste derrière toi. |
| Conduis au receleur | Tu choisis la voiture, ton partenaire part avec les sacs. Il les range d'abord dans le coffre : le jeu refuse ce trajet si le sac est seulement sur l'épaule. L'argent arrive après quelques minutes : c'est une vraie conduite. Une voiture ordinaire de la rue peut rester là-bas, et ton partenaire revient dans une autre. |
| Voiture à vendre | Tu choisis une voiture **volée**, ton partenaire la vend seul et l'argent arrive. Tes propres voitures sont toujours refusées. Les règles de prix et la limite par jour sont reprises de la boutique. |
| Prends le volant | Tu es au volant, à l'arrêt : ton partenaire sort, tu changes de siège, il conduit. |
| Reviens avec moi | Lâche tout et revient. |

- **Donner** : le sac ou l'arme se donnent et se reprennent depuis la roue.
- **Otages** : ton partenaire surveille la porte et renvoie ceux qui s'enfuient.
- **Monte en voiture** pendant le butin : ton partenaire te rejoint tout seul.
- Les choix du jeu restent dans la roue, sur leurs propres boutons.
- En mission, le jeu ne propose rien pour ton partenaire : les ordres sont coupés.

Pour couper le mod ou passer les textes en français ou en anglais : menu de VISE, page « Better Partner ».

## Limites connues

- Avec le VISE d'origine, l'acheteur n'a pas de nom dans l'appli de la banque après une vente, et on ne répond au message qui propose de se retrouver que par « Se retrouver » dans la roue, que le jeu grise un moment après la vente.
- Avec Lucia comme partenaire, on ne peut pas répondre à son message dans la conversation après une vente.
- Une manette PlayStation gérée par le lanceur lui-même peut être prise pour un clavier : le mod marche mais affiche des touches. Les symboles PlayStation n'ont pas encore été vus en jeu.
- Dans une rue passante, ton partenaire peut se retrouver hors d'une voiture volée. Il réessaie, puis abandonne : la voiture reste sur place et tu peux redonner l'ordre.
- Envoyer ton partenaire sur quelqu'un que tu vises n'a pas de bouton : quand tu vises, le jeu ne montre que ses propres choix. Un autre mod peut donner cet ordre (`kill`).
- Une voiture garée dans une cour privée peut lui prendre du temps : il tourne un moment avant de sortir par la route.
- Après « Pour le receleur », ton partenaire part seulement quand tu t'éloignes un peu. C'est le jeu qui fait ça.
- Recharger le mod coupe l'ordre en cours. L'argent d'une vente déjà faite arrive quand même.

`vise-patch/` contient nos changements à VISE 0.9.7, en code source, pour ceux qui le compilent. Le mod n'en a pas besoin.

## Est-ce sûr ?

Tu peux vérifier toi-même :

- **Rien de compilé.** Le mod est du texte Luau lisible et trois petites images. Pas de `.exe`, pas de `.dll`, pas d'installeur.
- **Pas d'internet.** Il n'y a aucun appel réseau. Cherche `http` ou `socket` dans `scripts/` : rien ne sort.
- **Aucun de tes fichiers n'est ouvert.** Ses réglages passent par le stockage de VISE. Il lit la mémoire du jeu par VISE et n'y écrit jamais directement.
- **Ce qu'il change :** ta partie en mode histoire. Il donne des ordres à ton partenaire, déplace des sacs et ajoute l'argent du butin et des ventes avec les commandes du jeu. C'est pour ça qu'il faut sauvegarder avant, et jouer hors ligne.
- **Le fichier chargé est la source sans ses commentaires.** Dans le [dépôt](https://gitlab.com/silvereyes/better-partner), lance `python tools/strip_comments.py`, puis `git diff` : rien ne change.

VISE est un autre projet, avec du code compilé. Prends-le sur sa propre page.

## Signaler un problème

Ouvre une « issue » sur la [page du code](https://gitlab.com/silvereyes/better-partner/-/issues), ou laisse un commentaire là où tu as pris le mod. Écris ta version de VISE, l'ordre donné, ce qui s'est passé, et les lignes de `vise.log` qui commencent par `better partner`. Relis-les avant et enlève ce que tu ne veux pas rendre public.

Ce mod a été écrit avec l'aide d'une IA (Claude).

## Licence

[GPL-3.0-or-later](LICENSE). Les emprunts sont listés dans [CREDITS.md](CREDITS.md). Projet de fan, sans lien avec Rockstar Games ni Take-Two Interactive.
