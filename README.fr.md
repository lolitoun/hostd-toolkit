# hostd-toolkit

[English](README.md)

Une petite boîte à outils pour un nœud [Sia](https://sia.tech) **hostd** sous **Windows**. Un double-clic suffit pour avoir :

- un **tableau de bord** dans ton navigateur (en français ou en anglais), accessible seulement depuis ton PC :
  - onglet **Disques** : ce que fait chaque disque (occupation %, MiB/s, Go lus et écrits sur la dernière heure, ce jour et
    les 7 derniers jours), le rythme annuel comparé à la limite du fabricant, les volumes hostd de chaque disque, la mémoire
    de hostd et de Windows ;
  - onglet **Rotation des écritures** (éteinte par défaut) : répartit les nouvelles données entre tes volumes en passant
    quelques-uns en lecture seule à tour de rôle ;
- **trois icônes près de l'horloge** : les données envoyées (bleu) et reçues (rose) par hostd aujourd'hui, sur les 24 dernières
  heures ou la dernière heure, et un voyant rond (vert, orange, rouge) qui résume le tableau de bord.

Il remplace [hostd-traffic-tray](https://github.com/lolitoun/hostd-traffic-tray), dont les icônes sont maintenant incluses.

> Windows 10 / 11 seulement (Windows PowerShell 5.1, déjà installé). Testé avec **hostd 2.12.2**.

Captures en anglais (la page passe en français d'un clic sur le drapeau).

![Onglet Disques](docs/disks.png)

![Onglet Rotation des écritures](docs/rotation.png)

Icônes près de l'horloge : envoyé (bleu), reçu (rose), voyant (rond) ![icônes](docs/tray-icons.png)

<details><summary>Autres captures</summary>

![Mémoire et 7 derniers jours](docs/disks-history.png)

![Volumes de la rotation des écritures](docs/rotation-volumes.png)

</details>

## Installation

1. Télécharge la dernière version et décompresse-la dans un dossier à elle, par exemple `C:\hostd-toolkit`.
2. **Avant** de décompresser : clic droit sur le zip, *Propriétés*, coche **Débloquer**, puis OK (sinon Windows peut refuser de lancer le script).
3. Double-clique sur **`hostd-toolkit.bat`**.

Au premier lancement, une fenêtre demande :
- l'adresse de l'API hostd : appuie sur **Entrée** pour garder `http://127.0.0.1:9980/api` (hostd sur le même PC) ;
- le **mot de passe de l'interface web de hostd**. Il est chiffré par Windows (DPAPI) pour ton compte utilisateur et rangé
  dans `data\hostd-password.dat` ; il n'est jamais écrit en clair. Pour le retaper : `hostd-toolkit.ps1 -ResetPassword`.

Ensuite le tableau de bord s'ouvre dans ton navigateur (`http://127.0.0.1:9970`) et les icônes apparaissent près de l'horloge
(parfois cachées derrière la flèche `^` : fais-les glisser sur la barre des tâches pour les garder visibles).

La fenêtre noire reste ouverte, réduite dans la barre des tâches : **c'est** hostd-toolkit. La fermer arrête tout.

## Arrêter

Utilise **Quitter** (en haut à droite du tableau de bord, ou clic droit sur une icône), ou appuie sur **Q** dans la fenêtre noire.
Les trois font la même chose : les volumes mis en lecture seule par la rotation sont rouverts, les données enregistrées, tout
s'arrête. hostd, lui, continue de tourner.

Fermer la fenêtre noire par la croix arrête aussi hostd-toolkit, mais laisse les volumes comme ils sont (3 en lecture seule au
plus). Au prochain lancement, la rotation reprend là où elle s'était arrêtée. Pour rester un moment sans hostd-toolkit, lance
une fois `hostd-toolkit.ps1 -Restore` : il rouvre les volumes et s'arrête.

## Le tableau de bord

**Le voyant** en haut montre la pire alerte du moment (le même sur les deux onglets) ; les raisons sont écrites dessous, et
*Ce que veut dire le voyant*, en bas de page, les liste toutes. L'icône de l'onglet et l'icône ronde près de l'horloge prennent sa couleur.

**Disques** : clique sur **Modifier les données des disques** pour nommer tes disques (un disque dans un boîtier USB porte
souvent le nom du boîtier) et taper la **limite du fabricant** en To/an (dans la fiche technique : souvent 55, 180, 300 ou 550).
Le *rythme du jour* est la somme des lectures et écritures du jour, projetée sur un an : il faut 30 minutes de mesure ; avant,
le rythme d'hier est affiché en gris.

Les chiffres des disques viennent des compteurs de Windows : ils comptent ce que les disques lisent et écrivent vraiment. Ils
sont plus élevés que le trafic réseau de hostd, car hostd lit et écrit toujours des secteurs entiers de 4 Mio (voir l'aide de la page).

**Rotation des écritures** (éteinte par défaut) : hostd choisit seul le volume qui reçoit les nouvelles données. Le seul levier
est l'option *lecture seule* d'un volume. Quand tu allumes la rotation :
- un volume en écriture qui a reçu *N* Go (2,5, 5, 10 ou 20) passe en lecture seule ;
- **jamais plus de 3 volumes en lecture seule** : le plus ancien est d'abord rouvert ;
- un changement à la fois, vérifié dans la liste des volumes de hostd, puis 30 s d'attente ;
- garde-fou : si la mémoire de hostd dépasse 10 Go, tous les volumes sont rouverts et la rotation s'éteint toute seule.

Pourquoi jamais plus de 3 : pour placer chaque nouveau secteur, hostd parcourt les cases libres de *tous* les volumes, et seulement
ensuite écarte ceux en lecture seule. Des volumes en lecture seule avec beaucoup de place rendent ce parcours très lent (vu : mémoire
de hostd à 14-24 Go avec 9 volumes sur 10 en lecture seule). Il faut au moins 3 volumes.

## Fichiers

| Fichier | Rôle |
|---|---|
| `hostd-toolkit.bat` | le lanceur |
| `hostd-toolkit.ps1` | le programme (PowerShell, commenté) |
| `dashboard.html` | la page du tableau de bord |
| `config.json` | tes réglages, créés au premier lancement (langue, échelles, noms et limites des disques, rotation...) |
| `data\` | mot de passe (chiffré), historique (14 jours), courbes enregistrées, état de la rotation, journaux (30 jours) |

Les données sont enregistrées toutes les 5 minutes et à l'arrêt : les courbes continuent au lancement suivant.
Pour mettre à jour, remplace les trois premiers fichiers et garde `config.json` et `data\`.

## Avec quoi il parle

- les compteurs de performance de Windows (en mémoire ; il ne touche pas au contenu de tes disques) ;
- l'API de hostd à l'adresse donnée : `GET /api/volumes`, `GET /api/metrics`, et `PUT /api/volumes/:id` (option lecture seule)
  **seulement** quand tu allumes la rotation des écritures.

Le tableau de bord n'écoute que sur `127.0.0.1` (pas joignable depuis ton réseau) et chaque appel exige un jeton aléatoire.
Rien n'est envoyé ailleurs, rien n'est téléchargé.

## Si ton antivirus se plaint

Certains antivirus se méfient des scripts PowerShell. hostd-toolkit évite ce qui les déclenche d'habitude : pas de fenêtre cachée,
pas de déclarations d'API Windows, pas de texte codé, aucun téléchargement, un code lisible et commenté. Le `.bat` utilise seulement
`-ExecutionPolicy Bypass` pour que Windows lance ce script-là, sans changer les réglages de ton système.

Si Windows Defender (ou un autre antivirus) le bloque quand même :
1. vérifie que les fichiers sont bien ceux de la version publiée : dans PowerShell, `Get-FileHash .\hostd-toolkit.ps1` doit donner
   l'empreinte **SHA-256** publiée avec la version ;
2. débloque le zip (étape 2 de l'*Installation*), ou autorise le fichier dans *Sécurité Windows > Protection contre les virus et menaces > Historique de protection*.

## Licence

MIT, voir [LICENSE](LICENSE). Sans lien avec la Sia Foundation.
