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
3. Ne pas casser l'interface des joueurs. Son thème reste personnalisable par partie. Le style « Instrument » en devient le thème par défaut.
   - Les parties existantes gardent leur thème actuel.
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
- Champs : rayon 11 px environ, hauteur minimale 44 px.
- Photos : angles droits, format 4/3 dans les grilles du back-office.
- Relief léger : une seule ombre douce, pas de dégradé ni de biseau.

**Boutons, style « Cadran »** (maquette `Final`, à appliquer à tout le back-office)
- Libellé aligné à gauche, icône à droite dans un logement carré arrondi. Hauteur 58 px, rayon 18 px, logement 42 px, rayon 12 px.
- Principal : fond `#1C1B19`, texte blanc, logement clair. Un seul par bloc.
- Secondaire : fond `#EFECE6`, logement blanc. Au survol, le logement devient noir et son icône blanche.
- Dans le menu : fond `#D8D4CB`, hauteur 54 px.
- Onglets d'équipe : dans une même barre `#D3CFC6`, l'onglet actif est une carte claire. Nombre à corriger dans un carré orange.
- État d'une photo : même bouton, logement vert `#177A42` avec une coche ou rouge `#C0301C` avec une croix.

**Accessibilité** : contraste du texte d'au moins 4,5:1, tout utilisable au clavier, et une information jamais portée par la seule couleur pour les lecteurs d'écran.

---

## 4. Navigation
Menu latéral à gauche, identique sur tous les écrans d'une partie :
- Balise et lien « Mes parties ».
- Onglets : Partie, Équipes, Thème, Réglages.
- Liste des missions, numérotées et groupées par session, avec le fil rouge à la fin.
- Une mission clé est rangée en premier dans la session qu'elle ouvre, avec la mention « Clé ». Exemple : « Où va-t-on ? », dont la réponse est Charolles, est dans l'étape 2, Charolles.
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
- Mission clé : un encart rappelle la session que la bonne réponse dévoile.
- À droite : aperçu côté joueurs et maximum de points par équipe, calculés en direct.

### 5.3 Mission, onglet Correction
Maquette : `Final`, captures `admin-correction-*.png`. Elle remplace l'onglet Correction visible dans `Instr`.

**Grille**
- Équipes en haut, avec le nombre de photos à corriger. Rien quand tout est corrigé.
- Pas de numéro ni d'heure sur les photos. Nombre de personnes comptées en bas à gauche : « ×2 ». Si le bonus dépend du nombre de personnes, afficher le total : « Personnes comptées : 4 sur 5 ».
- Photo à corriger : cadre orange, sans étiquette.
- Photo corrigée : bouton d'état toujours visible en bas à droite, « Validée » avec un logement vert ou « Refusée » avec un logement rouge. Si une raison est donnée, elle remplace « Refusée » : « Illisible », « Hors sujet », « Doublon ». Ni voile ni filtre de couleur sur la photo.
- Vignette de moins de 200 px de large : garder seulement le carré coloré, sans texte. Le libellé reste lu par les lecteurs d'écran.

**Deux façons de corriger**, avec un choix en haut à droite : « Image par image » ou « Par sélection ». Garder le dernier choix en mémoire. Changer de mode vide la sélection.

**Mode Image par image**
- Clic sur la photo : l'agrandir. Pas de bouton zoom, pas de rond de sélection.
- Au survol : Refuser et Valider en bas à droite, corbeille en haut à droite. Sur une photo corrigée, seule l'action inverse est proposée.
- Corbeille : confirmation sur place, « Supprimer ? Non / Oui ». La suppression est définitive et réservée aux photos à retirer. Un refus garde une trace.

**Photo agrandie**
- Mêmes boutons, plus Précédente et Suivante. Une décision passe à la prochaine photo à corriger. À la dernière, la vue se ferme.
- « Corriger en grand » ouvre la première photo à corriger.
- Raccourcis : V valider, R refuser, flèches, Échap.

**Mode Par sélection**
- **Aucun bouton au survol des photos.** Les boutons d'état des photos déjà corrigées restent visibles.
- Un rond sur chaque photo. Clic n'importe où sur la photo : la sélectionner. Double-clic : l'agrandir.
- Dès qu'une photo est sélectionnée, une barre apparaît en bas : tout désélectionner, nombre de photos, Supprimer, Refuser, Valider.
- **Après une validation, toutes les photos encore à corriger sont présélectionnées** : « 3 photos restantes », et Refuser devient le bouton mis en avant. Rien n'est refusé sans un clic. Toucher une photo ou la croix quitte cette présélection.

**Prévenir l'équipe**
- Attendre 10 secondes avant d'envoyer un refus à l'équipe, pour laisser le temps de corriger une erreur. Si la décision change entre-temps, n'envoyer que la dernière. Grouper les refus en un seul message.

**À droite et cas particuliers**
- Points de l'équipe, actions (Corriger en grand, Doublons possibles, Ajouter une photo), bonus à cocher, points des équipes sur cette mission.
- Points : seules les photos validées comptent. Mission non répétable : points de base donnés une seule fois.
- Une équipe est corrigée dès qu'aucune photo n'attend. Une nouvelle réponse la remet « à corriger ».
- Équipe sans réponse : permettre de valider quand même, par exemple pour un objet remis en main propre.
- Mission automatique : « Rien à corriger ici », sauf réponses presque justes.
- Écran tactile : mêmes modes. En image par image, un appui ouvre la photo en grand.
- À concevoir : l'affichage d'une vidéo, d'un texte ou d'une position GPS dans la grille.

### 5.4 Doublons
- Recherche au sein d'une même équipe et d'une même mission. Deux équipes peuvent photographier le même lieu.
- Fichier identique : bloqué à l'ajout. Le joueur voit « Photo déjà envoyée » (voir 6.5). Les autres photos de la sélection partent quand même.
- Photo très ressemblante : acceptée et signalée. Jamais de refus automatique.
- Les deux photos portent la même étiquette noire, « Doublon 1 », tant que l'une des deux est à corriger et qu'aucune n'est refusée.
- **Remplace le fonctionnement actuel** : l'étiquette ne se transforme plus en deux boutons, et aucun bandeau ne s'affiche après un refus.
- Refuser et Valider sont au même endroit que sur les autres photos, en bas à droite. L'infobulle précise « Refuser, c'est un doublon ».
- Doublon refusé : le bouton d'état affiche « Doublon » avec le carré rouge, l'étiquette disparaît des deux photos et l'autre reste à corriger normalement.
- Doublon accepté : le bouton d'état affiche « Validée » avec le carré vert.
- Si une photo refusée comme doublon est remise en jeu, l'étiquette revient.
- Un clic sur l'étiquette, ou sur « Doublons possibles », ouvre la comparaison côte à côte : « Quelle photo garder ? »
  - **Garder celle-ci** : valide cette photo et refuse l'autre avec la raison « Doublon ».
  - **Garder les deux, ce n'est pas un doublon** : valide les deux et retire l'étiquette.
  - Fermer : ne change rien.
- Valider les deux photos d'une paire en même temps, ou une photo dont le double est déjà validé, ouvre la comparaison au lieu de valider.
- Refuser une photo signalée comme doublon enregistre la raison « Doublon » sans la demander. Si les deux sont refusées ensemble, la raison est demandée comme d'habitude.
- Limite connue : un même lieu sous deux angles ne sera pas toujours détecté.

### 5.5 Raisons de refus
- Le refus est immédiat. Une barre propose ensuite, sans obliger : Hors sujet, Illisible, Sans joueur, Non. Jamais pour un doublon.
- La raison est affichée sur la photo et montrée à l'équipe. Elle s'applique à toutes les photos refusées ensemble.
- L'équipe voit la raison en touchant la photo refusée dans « Vos photos », par exemple « Photo refusée, hors sujet », avec « Choisir une autre photo » et « Retirer la photo ».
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
- **Nom visible par les joueurs**, réglable pour chaque session : dès le début, à l'ouverture, ou après une mission clé à choisir dans une liste.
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

## 6. Interface des joueurs
Maquettes : `captures/joueurs-*.png`. Le tutoiement ou le vouvoiement des textes actuels est à conserver partout de la même façon, les maquettes mélangent les deux.

### 6.1 Rejoindre la partie
- Garder la disposition actuelle : code de la partie, recherche par nom, liste avec l'équipe sous chaque nom, « Déjà pris » barré et non cliquable. Seul le style change.
- La recherche ignore les accents et les majuscules.

### 6.2 Liste des missions
- En haut : équipe, rang, points validés, et points en attente à part (« 728 pts, + 80 en attente »).
- Onglets : « Étape 1 », « Étape 2 »… puis « Fil rouge ». Jamais le nom de la session dans l'onglet, il peut être confidentiel. Partie sans session : pas d'onglets.
- Le nom de la session s'affiche sous les onglets une fois révélé, avec l'heure de fin.
- Missions numérotées, avec les mêmes numéros que dans le back-office.
- Les missions terminées, ou qui ont atteint le maximum de réponses, passent en bas de la liste. Une réponse envoyée mais pas encore corrigée descend aussi.
- Statut sur chaque mission : à faire, en cours, en attente, réussie, photo refusée, « Bonus : il manque 2 personnes ».

### 6.3 Étapes cachées et mission clé
- Une étape non révélée porte un cadenas. En l'ouvrant, l'équipe voit la mission clé, avec son champ de réponse directement sur la carte.
- Derrière : des cartes floutées sous un voile sombre. **Leur contenu doit être un texte neutre** : ni les vrais titres, ni le nom de la session ne doivent être envoyés au navigateur avant la bonne réponse. Un simple flou CSS ne protège rien.
- La réponse peut être un mot, un nom ou un nombre. Le clavier s'adapte.
- La bonne réponse révèle le nom et les missions, pour toute l'équipe. La vérification se fait côté serveur.
- La mission clé reste visible ensuite, avec les missions terminées.
- Horaires : une mission clé peut être tentée dès l'ouverture de sa session. À confirmer, voir partie 10.

### 6.4 Page d'une mission
- Image en pleine largeur, collée en haut. Retour en pastille posée sur l'image, toujours visible au défilement.
- Puis : numéro et titre, description, « À savoir », points et type de réponse, bonus.
- **Carte Bonus** sur toute mission qui en a un, y compris répétable : condition et points. Si le bonus dépend du nombre de personnes, elle montre la progression (« 3 / 5 », « Il manque 2 personnes »).
- Mission répétable : compteur « 6 / 50 », barre validées et en attente, grille de toutes les photos de l'équipe avec leur statut.
- **Bouton fixe en bas**, sans bandeau : le contenu défile derrière.

### 6.5 Répondre
Le bouton dépend des types attendus :

| Réponse attendue | Bouton | Ce qui s'ouvre |
|---|---|---|
| Photos ou vidéo seulement | Ajouter une photo, des photos, une vidéo | Le sélecteur du téléphone, sans couche intermédiaire |
| Un seul autre type | Répondre | Une couche par le bas avec le champ |
| Plusieurs types | Répondre | Une couche par le bas avec la liste des réponses à donner |

- Plusieurs types, **tous demandés** : « Il faut les deux réponses pour cette mission ». Chaque réponse envoyée est cochée. L'équipe peut finir plus tard, avec « Continuer la réponse ».
- Plusieurs types, **un au choix** : « Une seule réponse suffit, à vous de choisir ». La première réponse envoyée termine la mission. La page affiche « 1 photo ou 1 nombre ».
- Ce comportement suit le réglage « L'équipe envoie » de l'onglet Rédaction.
- Erreur : la couche reste ouverte, avec un message. Bonne réponse : elle se ferme et la mission affiche « Bonne réponse ».
- **Clavier du téléphone** : la couche doit remonter au-dessus. Sur iPhone, le clavier peut cacher « Valider ». Utiliser `visualViewport` et tester sur un appareil réel, pour la couche et pour la mission clé.
- La couche se ferme avec la croix, un appui à côté ou Échap, et garde le focus tant qu'elle est ouverte.

**Après l'ajout d'une photo**, une seule vue : la photo en grand en haut, le résultat en dessous.
- Doublon : « Photo déjà envoyée », avec « Choisir une autre photo » et « Retirer la photo ».
- Le nombre de personnes compte pour la mission : « Combien êtes-vous ? », nombre prérempli, boutons − et +, « sur 5 joueurs ». Plusieurs photos passent une par une : « Photo 1 sur 2 ».
- Sinon : rien ne s'affiche, la photo part directement.

**Texte**
- Zone de texte dans la couche, avec compteur (« 0 / 300 », maximum réglable par mission). Texte vide : message d'erreur, rien n'est envoyé.
- Une fois envoyé : le texte s'affiche sur la mission, « En attente de correction ». Correction automatique possible pour une réponse courte (voir 6.9).

**Position GPS**
- La position est demandée à l'ouverture de la couche, jamais avant. Une seule position envoyée, aucun suivi.
- Afficher la précision (« Précise à 8 m ») et un bouton « Actualiser ». Précision trop faible pour le rayon de la mission : le dire et proposer d'actualiser avant l'envoi.
- Localisation refusée : expliquer comment l'autoriser, avec « Réessayer ».
- Vérification côté serveur, avec le point attendu et un rayon réglable. Mauvais endroit : « Ce n'est pas le bon endroit », sans indiquer la distance ni la direction.

**Vidéo**
- Vérifier la durée maximale de la mission avant l'envoi. Trop longue : « Vidéo trop longue », avec « Choisir une autre vidéo » et « Retirer la vidéo ».
- Pendant l'envoi : progression en pourcentage et en Mo, « Annuler l'envoi », et rappel de garder l'app ouverte.
- Connexion coupée : « Envoi interrompu », la vidéo est gardée, avec « Réessayer ». Reprendre où l'envoi s'est arrêté si l'hébergement le permet.

### 6.5 bis Supprimer une réponse
- Photo, vidéo ou texte : suppression possible tant que la réponse n'est pas corrigée, avec confirmation. **Pas de modification** : on supprime, puis on renvoie.
- Photo : toucher la vignette dans « Vos photos », puis « Supprimer la photo ». Une photo validée s'ouvre aussi, mais sans ce bouton.
- N'importe quel membre de l'équipe peut supprimer.
- Vérifier côté serveur que la réponse n'a pas été corrigée entre-temps. Dans ce cas, refuser la suppression et afficher le nouveau statut.
- La suppression met à jour le compteur, les points en attente et le nombre de personnes du bonus. Une photo supprimée peut être renvoyée sans être vue comme un doublon.
- Les missions à bonus affichent aussi « Vos photos », avec le nombre de personnes de chacune (« ×2 »).

### 6.6 Nombre de personnes
- L'app compte les personnes sur la photo, le joueur peut corriger. Aucun prénom à cocher, pas de reconnaissance faciale.
- Compter dans le navigateur si possible, pour ne pas envoyer les photos à un service extérieur. Si le comptage échoue, partir de 1.
- Nombre entre 1 et la taille de l'équipe.
- Réglage de la mission : tous sur la même photo, ou répartis sur plusieurs. Dans le second cas, on additionne, sans dépasser la taille de l'équipe.
- Une photo refusée ne compte pas dans le total.
- L'app ne sait pas si une même personne apparaît sur deux photos : le correcteur en juge.
- Une réponse incomplète reste envoyable.

### 6.7 Photos sur iPhone
Un appui sur « ouvrir depuis ma galerie » ne déclenche rien sur certains iPhone. Cause inconnue. Pistes :
- ouverture du sélecteur par du code après une étape asynchrone ;
- champ fichier masqué ou absent au moment de l'appui ;
- lien ouvert dans le navigateur intégré d'une messagerie ;
- attributs `capture` ou `accept`.

Attendu : champ fichier natif, sélection multiple sur les missions répétables, message clair en cas d'échec.

### 6.8 Règles des réponses
- Une seule réponse par équipe et par mission, dans laquelle les fichiers s'ajoutent. Chaque photo a son propre statut.
- Séparer le nombre de fichiers acceptés et le nombre de validations qui rapportent des points. Une mission non répétable accepte aussi plusieurs photos (10 par défaut, réglable).
- Plusieurs membres peuvent compléter la même réponse sans s'écraser.
- Supprimer tant que la réponse n'est pas corrigée (voir 6.5 bis).
- Vidéos : compresser si possible. Proposer une limite de poids d'après celles de l'hébergement.

### 6.9 Réponses automatiques
- Nombre : clavier numérique, tolère les espaces et l'unité (« 6 159 jours »), marge d'erreur réglable.
- Texte court : ignore majuscules, accents, tirets et articles.
- Type attendu affiché au joueur. L'organisateur ne voit jamais de regex.
- Autres réponses acceptées, et champ « Tester une réponse ».
- Réponse presque juste : envoyée en correction manuelle, sauf pour une mission clé.
- Nombre d'essais réglable.

### 6.10 Classement
- Points validés en gros, points en attente en orange. Le rang suit uniquement les points validés.

### 6.11 Pas encore maquetté
À concevoir dans le même style, puis à faire valider :
- objet à remettre en main propre ;
- session pas encore ouverte ;
- page Équipe.

---

## 7. Lots

| Lot | Contenu | Validé quand |
|---|---|---|
| **0** | Analyse du code et plan | Réponses de la partie 2 relues |
| **1** | Photos sur iPhone | Ça marche sur un iPhone réel, dans Safari, dans Chrome et depuis WhatsApp, ou un message invite à ouvrir Safari |
| **2** | Style, menu latéral et écrans existants du back-office | Toutes les fonctions actuelles restent accessibles, sur ordinateur et téléphone |
| **3** | Interface des joueurs : style, page de mission, bouton et couche de réponse | Répondre fonctionne sur iPhone et Android, clavier ouvert compris |
| **4** | Réponses à plusieurs photos et onglet Correction | 6 équipes de 50 photos se corrigent sans quitter l'écran |
| **5** | Doublons et raisons de refus | Un fichier envoyé deux fois est bloqué, une paire ressemblante est signalée, l'équipe voit la raison |
| **6** | Vue d'ensemble, classement, barres de sessions, étapes cachées et missions clés | Une partie avec sessions et une partie sans session s'affichent bien. Le nom d'une étape cachée est introuvable, même dans les données reçues par le navigateur |
| **7** | Nombre de personnes, bonus, réponses automatiques typées | Le joueur sait ce qu'il manque pour la mission et pour le bonus |

## 8. Plus tard
- Export de toutes les photos par équipe et par mission, puis copie vers Google Drive si besoin.

## 9. Hors périmètre
- iCloud.
- Version commerciale : site dédié et connexion par code reçu par email.

## 10. Questions ouvertes
- Tous les types demandés, mais le nombre est faux et la photo bonne : proposition, signaler l'erreur et laisser le correcteur décider.
- « Toute l'équipe sauf le photographe » : à proposer comme option ?
- Une mission clé peut-elle être tentée avant l'heure d'ouverture de l'étape qu'elle dévoile ?
- Une équipe bloquée sur une mission clé : indice, ou déblocage par l'organisateur ?
- Faut-il masquer le classement en fin de partie ?
- Combien de temps conserver les photos après une partie ?
