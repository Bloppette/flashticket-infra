# Plan de reprise après sinistre : FlashTicket

> Squelette à compléter. Un plan est jugé sur sa précision : quelqu'un qui n'a pas écrit ce document doit pouvoir l'exécuter.

## 1. Objectifs
- RPO : 5 minutes (perte de données maximale acceptée)
- RTO : 30 minutes (durée d'indisponibilité maximale acceptée)

## 2. Composants et protection
| Composant | Donnée critique ? | Protection (sauvegarde, réplication, code) | Fréquence | Où est la copie |
|---|---|---|---|---|
| Table orders | | | | |
| Table idempotency | | | | |
| File et DLQ | | | | |
| Fonctions | | | | |
| VM ticketpdf | | | | |

## 3. Procédure de reprise (pas à pas, avec les commandes exactes)
1. Détecter : quel signal, qui regarde quoi ?
2. Décider : quel critère déclenche la restauration ?
3. Recréer les ressources :
4. Restaurer les données :
5. Vérifier :

## 4. Rôles
- Responsable d'incident :
- Opérateur :
- Scribe :

## 5. Critère de fin
La reprise est terminée quand `make smoke` est au vert.
