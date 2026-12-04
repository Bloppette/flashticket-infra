# REPORT-j4

## 1. Coûts : avant / après estimé (partie A, mois type)
Date de relevé : 04/12/2026. Estimation de référence AWS en USD pour `us-east-1` (N. Virginia), hors taxes et avant crédits/offres gratuites. Elle sert à comparer les architectures sur les hypothèses saisies dans `data/cost-model.csv` ; ce n’est ni une facture ni un prix vérifié pour la région réelle du projet. Les types non fournis sont modélisés par des instances proxy : EC2 `c7g.large` (2 vCPU / 4 Gio) et `c7g.xlarge` (4 vCPU / 8 Gio), RDS PostgreSQL `db.m7g.large` (2 vCPU / 8 Gio) et ALB avec 1 LCU/h.

| Architecture | Avant, prix catalogue | Après, scénario |
|---|---:|---:|
| FlashTicket | 119,52 $/mois | 43,49 $/mois |
| Toujours allumée | 644,63 $/mois | — |

| Poste FlashTicket | Avant | Après | Hypothèse |
|---|---:|---:|---|
| Lambda `create-order` + `process-order` | 0,0637 $ | 0,0637 $ | 512 Mo, durées moyennes des 100 essais simulés, 55 000 requêtes et 3 162,975 Go-s. |
| SQS | 0,0600 $ | 0,0600 $ | 0,15 million de requêtes Standard à 0,40 $/million. |
| DynamoDB (opérations + stockage) | 0,3500 $ | 0,3500 $ | 150 000 écritures, 50 000 lectures et 1 Go-mois. |
| Kinesis, 1 shard provisionné | 10,8007 $ | 10,8007 $ | 720 heures de shard + 50 000 PUT de 25 Ko maximum. Le scale-to-zero n’est pas retenu : supprimer/recréer un flux peut interrompre les consommateurs ou perdre des événements. |
| VM `ticketpdf` | 52,2000 $ | 17,0640 $ | `c7g.large` On-Demand remplacée par Spot au tarif indicatif observé de 0,0237 $/h. Ce prix varie selon la zone et la disponibilité ; interruption possible, non inclus dans un engagement de capacité. |
| Journaux CloudWatch | 2,9500 $ | 2,6500 $ | Ingestion de 5 Go inchangée ; stockage ramené de 15 à 5 Go-mois en passant de 90 à 30 jours. |
| VM de dev | 52,2000 $ | 11,6000 $ | `c7g.large` planifiée à 160 h/mois (20 jours ouvrés × 8 h), au lieu de 720 h. |
| Sortie réseau | 0,9000 $ | 0,9000 $ | 10 Go à 0,09 $/Go avant allocation gratuite partagée. |
| **Total FlashTicket** | **119,5244 $** | **43,4884 $** | **Économie estimée : 76,0360 $/mois, soit 63,6 %.** |

L’architecture « toujours allumée » : 3 `c7g.xlarge` = 313,20 $ ; ALB = 16,20 $ de base + 5,76 $ pour l’hypothèse 1 LCU/h ; 2 RDS `db.m7g.large` = 241,92 $ ; stockage DB gp3 = 11,50 $ ; VM `ticketpdf` = 52,20 $ ; journaux = 2,95 $ ; sortie réseau = 0,90 $. **Total estimé : 644,63 $/mois.** Le stockage de base est pris tel que fourni (100 Go-mois pour la paire) et les coûts de sauvegarde, EBS, IPv4, taxes et transfert inter-AZ ne sont pas inclus.

Calcul Lambda à 512 Mo avec le prix de référence 0,0000166667 $/Go-s et 0,20 $/million de requêtes :

| Mémoire | `create-order` $/mois (p95) | `process-order` $/mois (p95) | Total fonctions $/mois |
|---:|---:|---:|---:|---:|
| 128 Mo | 0,06292 (626 ms) | 0,01286 (1 327 ms) | 0,07578 |
| 256 Mo | 0,06370 (313 ms) | 0,01286 (637 ms) | 0,07656 |
| 512 Mo | 0,05368 (124 ms) | 0,01004 (246 ms) | **0,06372** |
| 1 024 Mo | 0,08500 (104 ms) | 0,01566 (204 ms) | 0,10066 |
| 2 048 Mo | 0,14710 (95 ms) | 0,02853 (189 ms) | 0,17563 |

**Choix mémoire : 512 Mo**, meilleur coût mesuré des options listées tout en restant sous le SLO p95 de 500 ms pour les deux fonctions. 256 Mo n’est pas moins cher et `process-order` dépasse ce SLO ; 128 Mo dépasse le SLO pour les deux fonctions. Il s’agit d’un jeu simulé, pas d’un dimensionnement de production.

Sources et tarifs relevés le 04/12/2026 : [Lambda](https://aws.amazon.com/lambda/pricing/), [SQS](https://aws.amazon.com/sqs/pricing/), [DynamoDB](https://aws.amazon.com/dynamodb/pricing/), [Kinesis](https://aws.amazon.com/kinesis/data-streams/pricing/), [CloudWatch](https://aws.amazon.com/cloudwatch/pricing/), [ALB](https://aws.amazon.com/elasticloadbalancing/pricing/), [transfert sortant et allocation gratuite](https://aws.amazon.com/ec2/pricing/on-demand/), [tarifs EC2 c7g.large](https://www.doit.com/compute/compute/aws/us-east-1/c7g.large), [EC2 c7g.xlarge](https://www.doit.com/compute/spot/us-east-1/c7g.xlarge), [RDS PostgreSQL db.m7g.large](https://cloud-credits.org/prices/rds). Les pages AWS décrivent les unités et règles de facturation ; les prix EC2/RDS par type sont des relevés tiers de tarifs AWS, à vérifier dans le calculateur AWS avec la région réelle.

Les totaux sont des prix catalogue bruts : par exemple les 0,15 million de requêtes SQS et les 10 Go sortants peuvent être couverts par les allocations gratuites AWS si elles sont encore disponibles au niveau du compte. Les charges Lambda et CloudWatch peuvent aussi être réduites par des allocations gratuites. Les crédits et gratuités sont volontairement exclus du comparatif.

## 2. Empreinte carbone (SCI par commande)
SCI = ((E × I) + M) / R. **Non calculable avec les fichiers fournis** : `mesures-fonctions.csv` contient des durées simulées, mais aucune consommation d’énergie mesurée/estimée (E) ni allocation des émissions incorporées du matériel (M). Une valeur numérique complète serait donc inventée.

Pour une approximation d’intensité du réseau français : RTE indique 20,0 gCO₂e/kWh pour la consommation électrique en France en 2025 ([Bilan électrique 2025 – émissions](https://analysesetdonnees.rte-france.com/bilan-electrique-2025/emissions), consulté le 04/12/2026). Cela donne I = 0,020 kgCO₂e/kWh, à utiliser seulement comme proxy : ce n’est pas un facteur spécifique aux centres de données AWS et ne correspond pas à la région de prix `us-east-1`. R est à définir comme 50 000 commandes abouties sur le mois. Il manque E par ressource et M alloué par commande pour publier le SCI.

## 3. Game day
**Exercice non exécuté dans cette session** : T0 doit être annoncé par le formateur et la suppression de `orders` doit être faite dans l'environnement de test. Je n'ai pas supprimé de table ni lancé la charge contre une URL dont l'environnement n'a pas été vérifié. `chronologie.csv` et les résultats de restauration ne sont donc pas disponibles; ne pas interpréter les valeurs ci-dessous comme un succès.

| Mesure | Objectif | Mesuré |
|---|---|---|
| MTTD = détection − T0 | À mesurer pendant le game day | Non mesuré — pas de T0 |
| RTO = vérification (`make smoke` vert) − T0 | ≤ 30 min | Non mesuré — reprise non exécutée |
| RPO = T0 − dernière commande antérieure à T0 retrouvée | ≤ 5 min | Non mesuré — table non restaurée |

Trois améliorations :
1. **Rendre la protection des données vérifiable** : activer le PITR de `orders` et des clés d'idempotence si elles sont séparées; alerter si la protection est désactivée; automatiser des sauvegardes natives et tester régulièrement une restauration isolée avec comparaison des commandes autour du point de reprise.
2. **Automatiser et répéter la reprise** : garder Terraform, versions des fonctions et configuration dans les dépôts distants; documenter le workspace/backend; script de restauration vers une nouvelle table, validation, puis bascule contrôlée afin d'éviter une table vide recréée par Terraform.
3. **Réduire le temps de détection et d'exécution** : alerter sur erreurs/p95 des fonctions, profondeur de file et DLQ; faire un game day régulier avec charge continue, rôles nommés, chronologie UTC et contrôle automatique des objectifs MTTD/RTO/RPO.

## 4. Leviers appliqués (partie C)
Les leviers appliqués dans `flashticket-infra` sont la mémoire Lambda et la rétention CloudWatch. Les ressources déjà présentes dans LocalStack ont été importées dans l'état Terraform local sans effacer les données. Le plan complet ne prévoit que quatre mises à jour en place : les deux fonctions et leurs deux groupes de journaux.

| Levier | Ressource Terraform | Avant | Après | Économie estimée/mois |
|---|---|---|---|---|
| Mémoire des fonctions | `aws_lambda_function.create_order` et `.process_order` | 128 Mo chacune | 512 Mo chacune | 0,01206 $ |
| Rétention des journaux CloudWatch | `aws_cloudwatch_log_group.create_order` et `.process_order` | Illimitée | 30 jours | 0,30 $ |

Les archives Lambda sont construites à partir du dépôt; l'application du plan ne remplace ni table, ni file, ni rôle. `terraform plan` complet : 0 création, 4 mises à jour en place, 0 destruction.

**Arbitrage sécurité/données** : aucun TTL n'est appliqué à `orders`, car il supprimerait des commandes utiles à l'audit et aux litiges. La rétention de 30 jours des journaux est un compromis de coût à confirmer avec les besoins d'audit.

Vérification : `scripts/verif-leviers.sh avant` puis `scripts/verif-leviers.sh apres-leviers` sur LocalStack. Les mesures brutes sont conservées dans `mesures/verif-avant.txt` et `mesures/verif-apres-leviers.txt`. Le run après application a terminé, mais **n'a pas satisfait les SLO** : k6 a atteint son plafond de 120 VUs, enregistré 304 requêtes échouées sur 304 et des timeouts; le p95 mesuré est de 1 min 6 s. Cette mesure reflète le test LocalStack sous charge, pas une mesure de production.
| SLO (jour 3) | Avant leviers | Après leviers |
|---|---|---|
| Latence : p95 < 500 ms | 1 min 13 s — KO | 1 min 6 s — KO |
| Disponibilité : erreurs < 0,1 % | 43,05 % — KO | 100 % (304/304) — KO |
| Fraîcheur : file vidée en moins de 60 s | 365 messages restants — KO | 0 message restant — OK |
| `make smoke` | API OK; idempotence KO (0 commande/1 attendue); DLQ OK en 196 s | API KO (202/400 absents); idempotence KO (0 commande/1 attendue); DLQ OK en 189 s |

Un `make smoke` exécuté séparément après la charge, avec le test DLQ désactivé, a également échoué sur les deux réponses API et l'idempotence.

Leviers ajustés ou annulés : aucun. Le test après leviers échoue sur les objectifs de latence, disponibilité et smoke; seule la file est vidée en moins de 60 s et la DLQ fonctionne. Le résultat ne permet pas de conclure que l'augmentation mémoire a amélioré le comportement sous charge, le générateur ayant atteint son plafond et tous les appels ayant expiré. L'arrêt planifié d'un environnement de dev n'a pas été retenu, car cette infrastructure ne contient pas de ressource Terraform correspondante.

## 5. Coûts : avant / après recalculé (configuration appliquée)
Projection mensuelle basée sur les mêmes hypothèses tarifaires que la partie A. Le total « avant » tient compte de la configuration LocalStack observée (128 Mo et journaux sans expiration); la ligne de référence de la partie A utilisait déjà 512 Mo.

| Poste FlashTicket | Avant ($/mois) | Après projeté ($/mois) | Estimation partie A après leviers ($/mois) | Écart expliqué |
|---|---|---|---|---|
| Fonctions Lambda | 0,07578 | 0,06372 | 0,06372 | Le jeu de mesures simulées estime 0,07578 $ à 128 Mo et 0,06372 $ à 512 Mo. |
| Journaux CloudWatch | 2,95 | 2,65 | 2,65 | Ingestion inchangée (2,50 $) ; stockage ramené de 15 à 5 Go-mois (0,45 $ à 0,15 $). |
| Tous les autres postes | 116,51 | 116,51 | 116,51 | Aucun autre levier inclus dans cette configuration. |
| **Total** | **119,54** | **119,22** | **119,22** | **Économie estimée : 0,31206 $/mois (0,26 %).** La référence de la partie A incluait déjà 512 Mo, mais supposait 90 jours de rétention. |

## 6. Arbitrages (une page, ou soutenance courte de 5 min si le formateur la retient)
La mémoire passe à 512 Mo car les mesures simulées de la partie A indiquent un meilleur coût et un p95 inférieur à 500 ms pour les deux fonctions. Les journaux passent à 30 jours pour réduire le stockage; cette durée doit rester compatible avec les besoins d'audit. Ne pas appliquer de TTL sur `orders` sans décision métier explicite. Le déploiement testé est LocalStack, pas AWS de production.

## 7. Retour de fin de module
- La décision d'architecture que nous prendrions différemment (proposition à personnaliser par le binôme) : formaliser dès la conception la rétention des données et la restauration, puis tester une restauration avant d'en avoir besoin en incident.
- La compétence du module que nous jugeons la moins acquise (à personnaliser par le binôme) : conduire une reprise chronométrée et prouver le RPO/RTO avec des données et des SLO mesurés.
