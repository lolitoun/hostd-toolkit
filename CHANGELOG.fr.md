# Historique des versions

[English](CHANGELOG.md)

## v1.0.0

Première version. hostd-toolkit réunit trois outils qui tournaient séparément sur un nœud hostd :
le tableau de bord des disques, la rotation des écritures et les icônes de
[hostd-traffic-tray](https://github.com/lolitoun/hostd-traffic-tray).

- Tableau de bord en français et en anglais (drapeaux), accessible seulement depuis ce PC.
- Onglet Disques : occupation %, débit, Go lus / écrits (heure, jour, 7 jours), rythme du jour comparé à la limite du
  fabricant, volumes hostd de chaque disque, mémoire de hostd et de Windows. Noms et limites des disques modifiables dans la page.
- Onglet Rotation des écritures, éteint par défaut : 3 volumes en lecture seule au plus, un changement à la fois, vérifié,
  garde-fou sur la mémoire.
- Un seul voyant pour tout (le même sur les deux onglets), avec ses raisons et la description de chaque alerte.
- Icônes près de l'horloge : données envoyées et reçues (jour, 24 h, 1 h) et un voyant rond ; menu pour ouvrir le tableau
  de bord ou quitter.
- Réglages et données gardés d'un lancement à l'autre (enregistrés toutes les 5 minutes et à l'arrêt).
- Mot de passe hostd demandé une seule fois, chiffré par Windows (DPAPI).
