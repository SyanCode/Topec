# Topec Tuning

Mod de tuning pour GTA VI sous VODKA, en mode histoire hors ligne. C'est un mod Lua pour ViceMenu, le menu fourni
avec [ViceHook](https://projects.ethanaldrich.net/vicehook/).

**État : version 0.1.0, jamais essayée dans le jeu.** Fais une copie de ta sauvegarde avant de l'utiliser.

## Ce qu'il fait

- **Peinture** : 18 couleurs ou un code hexa, sur 5 zones. Le jeu n'accepte que sa propre palette : le mod prend la
  teinte la plus proche.
- **Performances** : puissance moteur (jusqu'à x10), vitesse max, pneus increvables.
- **Pièces** : liste des pièces montées, à retirer ou à nommer.
- **Bibliothèque** : chaque voiture dans laquelle tu montes y ajoute ses pièces, à monter ensuite sur une autre.
- **Mes réglages** : sauvegarder une voiture, réappliquer le réglage (aussi automatiquement), la faire apparaître avec
  ta plaque.
- **Réparer et nettoyer**, **Annuler la dernière pièce**, **Remettre d'origine**.

## Installation

1. Lance le jeu une fois avec VODKA, puis ferme-le.
2. Installe ViceHook 0.27.0 ou plus récent avec son `install.bat`. Quand il demande quel menu installer, choisis
   **ViceMenu** (la touche Entrée seule installe Kerosene, qui n'est pas ViceMenu).
3. Copie le contenu de `mod/` dans `scripts\topec-tuning\`, à côté de `ViceMenu.asi`. Avec VODKA, c'est en général
   `<dossier de vodka.exe>\mods\scripts\topec-tuning\`.
4. En jeu, monte dans une voiture et appuie sur **Page précédente**, ou passe par F4 > Lua mods > Topec Tuning.

En cas de problème, regarde `ViceHook.log` dans le dossier `mods`.

## Limites

- Les pièces n'ont pas de nom : l'API Lua ne donne que leur identifiant. Tu peux leur en donner un.
- Une pièce prévue pour une autre voiture peut mal s'afficher. « Annuler la dernière pièce » revient en arrière.
- L'échelle de la vitesse max suit celle de GTA V (un pourcentage en plus) ; elle reste à vérifier dans GTA VI.
- L'adhérence, les freins et les rapports de boîte ne sont accessibles qu'aux plugins C++, pas aux mods Lua.
- La plaque ne peut être posée que sur une voiture que le mod fait apparaître.

## Fichiers tiers

`tools/` vient du modèle de mod de ViceHook 0.30.0 : voir `NOTICE.md` et `tools/LICENSE-vicehook`.
