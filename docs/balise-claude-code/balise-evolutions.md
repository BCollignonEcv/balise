# Balise : refonte du back-office et évolutions

## 1. Contexte
Balise est une application web de jeu de piste en équipe. Les joueurs répondent à des missions par photo, vidéo, texte ou position GPS. L'organisateur corrige.

Retour de la partie du 25 décembre 2026 (6 équipes, 27 joueurs, 18 missions, dont une répétable jusqu'à 50 fois) :
- La correction a pris le plus de temps : beaucoup de réponses et de doublons.
- Une seule personne corrige, en général.
- Sur certains iPhone, « ouvrir depuis ma galerie » ne faisait rien.
- Le classement en direct bouge peu, car presque tout attend une validation manuelle.
- Le back-office sert surtout sur ordinateur, parfois sur téléphone pour une retouche de dernière minute. Aujourd'hui, tout y tient dans une colonne étroite.

## 2. Consignes de travail
1. Lire le code existant et répondre d'abord, sans rien modifier :
   - la liste des pages et des composants du back-office ;
   - ce qui est partagé avec l'interface des joueurs ;
   - ce qui contredit ce document ou manque dans le modèle de données.
2. Proposer un plan, puis travailler lot par lot. S'arrêter après chaque lot pour validation.
3. Ne pas casser l'interface des joueurs. Son thème est personnalisable et reste indépendant du style du back-office.
4. Conserver les parties, missions et réponses existantes. Prévoir une migration si le modèle change.
5. Les maquettes jointes montrent le résultat visuel et le comportement attendus. Leur code n'est pas à copier : refaire les écrans avec les composants et la technologie du projet.
6. Les noms, photos et points en attente des maquettes sont des exemples.

---

## 3. Direction visuelle : « Instrument »
Un bel objet technique : gris pierre, noir, une pointe d'orange, titres en serif.

**Règle de couleur** : l'orange veut dire « à traiter » (photo à vérifier, points en attente, alerte). Seule exception, le point du logo.

| Rôle | Valeur |
|---|---|
| Fond de page | `#E4E1DA` |
| Cartes | `#FBFAF8` |
| Champs de saisie | `#FFFFFF`, bordure `#A29D92` |
| Texte, boutons principaux, barres | `#1C1B19` |
| Texte secondaire | `#55524C` |
| Filets et fonds de barre | `#E7E4DD` |
| Fond des onglets du menu | `#D3CFC6` |
| À traiter | `#F0561D`, texte `#1C1B19` dessus |
| Texte orange sur fond clair | `#A83200` |
| Refus et suppression | `#A3271B` |
| Alerte | fond `#F6DCCF`, texte `#6B2000` |

**Typographies**
- Newsreader 500 : nom Balise, titres de page et de bloc, noms de session dans le menu.
- Hanken Grotesk 400 à 700 : tout le reste, y compris les chiffres (chiffres à largeur fixe).

**Formes**
- Cartes : rayon 18 px, sans bordure, ombre `0 1px 2px rgba(40,36,30,.10), 0 18px 40px -22px rgba(40,36,30,.28)`.
- Boutons et champs : rayon 11 px environ, hauteur minimale 44 px.
- Photos : angles droits, format 4/3 dans les grilles.

**Accessibilité** : contraste du texte d'au moins 4,5:1, tout utilisable au clavier, et une information jamais portée par la seule couleur pour les lecteurs d'écran.

---

## 4. Navigation
Menu latéral à gauche, identique sur tous les écrans d'une partie :
- Balise et lien « Mes parties ».
- Onglets : Partie, Équipes, Thème, Réglages.
- Liste des missions, numérotées et groupées par session, avec le fil rouge à la fin.
- À droite d'une mission : nombre d'équipes qui restent à corriger. Rien si tout est corrigé.
- Bouton « Ajouter une mission ».
- Partie sans session : une seule liste, sans groupes.
- Prévoir une liste longue : défilement et sessions repliables.

Sur téléphone : barre en bas avec Partie, Missions, Équipes, Réglages.

## 5. Écrans

### 5.1 Vue d'ensemble
- Déroulé sur une ligne de temps : une barre par session, aux horaires réels, remplie selon les missions corrigées, puis la barre du fil rouge.
- **Partie sans session** : seulement la barre du fil rouge et « 13 missions corrigées sur 18 ». Cet écran n'est pas maquetté dans le style final.
- Classement : points validés, et points en attente en orange. Le rang suit uniquement les points validés.
- Missions à corriger, avec le nombre de photos.
- Points à vérifier : mission sans image, équipe nettement plus petite que les autres.
- Actions : copier le lien joueurs, reprendre la correction.

### 5.2 Mission, onglet Rédaction
Un seul écran par mission, avec deux onglets : Rédaction et Correction. L'onglet actif est conservé quand on change de mission.

- **Consigne** : titre, session, description, notes affichées dans « À savoir », image.
- **Réponse** : types acceptés à choix multiple (photo, vidéo, texte, nombre, position GPS).
- Si plusieurs types : « Un type au choix » (comportement actuel) ou « Tous les types cochés ».
- Si texte ou nombre : correction manuelle ou automatique, et bonne réponse.
- Si photo ou vidéo : qui doit y être (sans importance, une personne, toute l'équipe).
- **Mission répétable** : interrupteur et nombre maximum de validations.
- **Bonus** : interrupteur, condition, points, attribution (une fois, par personne avec un maximum, si toute l'équipe le fait).
- À droite : aperçu côté joueurs et maximum de points par équipe, calculés en direct.

### 5.3 Mission, onglet Correction
- Équipes en haut, chacune avec une pastille orange indiquant le nombre de photos à vérifier. Pas de pastille ni de texte quand tout est corrigé.
- Grille des photos de l'équipe. La première case, en pointillés, sert à ajouter une photo à la place de l'équipe.
- Pas de numéro ni d'heure sur les photos.
- **À vérifier** : cadre orange, sans étiquette.
- **Corrigée** : photo estompée, pastille ✓ ou ✕ en haut à droite.
- **Au survol** : boutons Refuser et Valider, y compris sur une photo déjà corrigée pour changer d'avis.
- **Au clic** : photo en grand sur place, avec Précédente, Refuser, Valider, Suivante. Une décision passe à la photo suivante.
- Raccourcis clavier dans la vue agrandie (proposition) : V valider, R refuser, flèches, Échap.
- Écran tactile : pas de survol, un appui ouvre la photo en grand.
- Une équipe est corrigée dès qu'aucune photo n'attend. Pas de bouton « tout valider ».
- À droite : points de l'équipe, bonus à cocher, barres de points des équipes sur cette mission.
- Points : seules les photos validées comptent. Mission non répétable : points de base donnés une seule fois.
- Une nouvelle réponse après correction remet l'équipe « à corriger ».
- Équipe sans réponse : permettre de valider quand même, par exemple pour un objet remis en main propre.
- Mission automatique : « Rien à corriger ici », sauf réponses presque justes.
- À concevoir : l'affichage d'une vidéo, d'un texte ou d'une position GPS dans la grille.

### 5.4 Doublons
- Recherche au sein d'une même équipe et d'une même mission. Deux équipes peuvent photographier le même lieu.
- Fichier identique : bloqué à l'envoi, avec un message.
- Photo très ressemblante : acceptée et signalée. Jamais de refus automatique.
- Les deux photos d'une paire portent la même étiquette noire : « Doublon 1 ».
- Bouton « 2 doublons possibles » pour n'afficher que ces photos.
- Vue agrandie : les deux photos côte à côte, avec le statut de l'autre.
- Au survol, au focus ou à l'appui sur l'étiquette, deux choix :
  - **Refuser, c'est un doublon** : refuse cette photo, affiche « Refusée : doublon », enregistre la raison et la montre à l'équipe.
  - **Ce n'est pas un doublon** : retire la mention sur les deux photos, sans les valider.
- L'autre photo n'est jamais validée automatiquement.
- Si la photo refusée est finalement validée, la mention revient sur les deux.
- Limite connue : un même lieu sous deux angles ne sera pas toujours détecté.

### 5.5 Raisons de refus
- Refus simple possible, sans raison.
- Raisons rapides facultatives : Doublon, Personne sur la photo, Hors sujet, Illisible.
- L'équipe voit la raison. Message pour un doublon : « Photo refusée : elle ressemble à une autre déjà envoyée. Vous pouvez en envoyer une nouvelle. »
- Une photo refusée ne compte pas dans le maximum de la mission.

### 5.6 Réglages et sessions
- Partie : nom, code, statut, début, fin des réponses.
- Sessions : une barre par session sur la durée de la partie.
  - Glisser la barre la déplace sans changer sa durée. Tirer un bord l'allonge ou la réduit.
  - Heures d'ouverture et de fermeture modifiables à la main, toujours synchronisées avec la barre.
  - Pas de 5 minutes au glissement, durée minimale de 15 minutes, jamais hors de la partie.
  - Si les horaires de la partie changent, les sessions s'y adaptent.
  - Renommer, ajouter et supprimer sur place.
- Le fil rouge couvre toujours toute la partie.
- Partie en cours : demander une confirmation si un changement ferme une session déjà ouverte.
- Actions sensibles séparées : réinitialiser les réponses (avec confirmation), dupliquer, archiver.

### 5.7 Équipes, Thème, Mes parties
- **Équipes** : toutes côte à côte, déplacement d'un joueur, ajout, alerte si une équipe est trop petite.
- **Thème** : réglages à gauche, aperçu téléphone à droite. Garder toutes les options actuelles, la maquette n'en montre qu'une partie.
- **Mes parties** : actives et archivées, création, copie d'une partie existante.

### 5.8 Téléphone
- Retouche rapide d'une mission : description, points, réponse, visibilité, puis accès à tous les réglages.
- Correction : une photo à la fois, Refuser et Valider en bas.
- Les autres écrans passent sur une colonne.

---

## 6. Évolutions côté joueurs

### Ajout de photos sur iPhone
Un appui sur « ouvrir depuis ma galerie » ne déclenche rien sur certains iPhone. Cause inconnue. Pistes :
- ouverture du sélecteur par du code après une étape asynchrone ;
- champ fichier masqué ou absent au moment de l'appui ;
- lien ouvert dans le navigateur intégré d'une messagerie ;
- attributs `capture` ou `accept`.

Attendu : champ fichier natif, sélection multiple sur les missions répétables, message clair en cas d'échec.

### Réponses
- Une seule réponse par équipe et par mission, dans laquelle les fichiers s'ajoutent. Chaque photo a son propre statut.
- Séparer le nombre de fichiers acceptés et le nombre de validations qui rapportent des points. Une mission non répétable accepte aussi plusieurs photos (10 par défaut, réglable).
- Plusieurs membres peuvent compléter la même réponse sans s'écraser.
- Compteur visible : « 7 / 50 envoyées ». L'équipe voit les photos déjà envoyées.
- Modifier ou supprimer tant que la photo n'est pas corrigée.
- Vidéos : limiter la durée, compresser si possible, afficher la progression, permettre de réessayer. Proposer une limite de poids d'après celles de l'hébergement.

### Présence et progression
- Le joueur coche les membres présents sur chaque photo. L'auteur n'est pas coché d'office, il tient souvent l'appareil.
- Réglage : tous sur la même photo, ou répartis sur plusieurs. Un membre compte une seule fois.
- Le joueur voit ce qui manque : « Mission complète. Bonus : il manque Marin et Franck ».
- Une réponse incomplète reste envoyable.
- Le correcteur voit le nombre de membres cochés.

### Réponses automatiques
- Nombre : clavier numérique, tolère les espaces et l'unité, marge d'erreur réglable.
- Texte court : ignore majuscules, accents, tirets et articles.
- Type attendu affiché au joueur. L'organisateur ne voit jamais de regex.
- Autres réponses acceptées, et champ « Tester une réponse ».
- Réponse presque juste : envoyée en correction manuelle.
- Nombre d'essais réglable.

---

## 7. Lots

| Lot | Contenu | Validé quand |
|---|---|---|
| **0** | Analyse du code et plan | Réponses de la partie 2 relues |
| **1** | Photos sur iPhone | Ça marche sur un iPhone réel, dans Safari, dans Chrome et depuis WhatsApp, ou un message invite à ouvrir Safari |
| **2** | Style, menu latéral et écrans existants | Toutes les fonctions actuelles restent accessibles, sur ordinateur et téléphone |
| **3** | Réponses à plusieurs photos et onglet Correction | 6 équipes de 50 photos se corrigent sans quitter l'écran |
| **4** | Doublons et raisons de refus | Un fichier envoyé deux fois est bloqué, une paire ressemblante est signalée, l'équipe voit la raison |
| **5** | Vue d'ensemble, classement, barres de sessions | Une partie avec sessions et une partie sans session s'affichent bien |
| **6** | Présence, progression, réponses automatiques typées | Le joueur sait ce qu'il manque pour la mission et pour le bonus |

## 8. Plus tard
- Comptage automatique des personnes sur une photo, dans le navigateur, comme simple alerte. Pas de reconnaissance faciale.
- Export de toutes les photos par équipe et par mission, puis copie vers Google Drive si besoin.

## 9. Hors périmètre
- iCloud.
- Version commerciale : site dédié et connexion par code reçu par email.

## 10. Questions ouvertes
- Tous les types demandés, mais le nombre est faux et la photo bonne : proposition, signaler l'erreur et laisser le correcteur décider.
- « Toute l'équipe sauf le photographe » : à proposer comme option ?
- Faut-il masquer le classement en fin de partie ?
- Combien de temps conserver les photos après une partie ?
