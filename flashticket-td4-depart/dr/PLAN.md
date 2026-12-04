# Plan de reprise après sinistre : FlashTicket

## 1. Objectifs et périmètre

- **RPO maximal : 5 minutes** pour les commandes confirmées.
- **RTO maximal : 30 minutes**, mesuré de T0 jusqu'au `make smoke` réussi.
- Le formateur annonce T0 et le scénario. Ne pas supprimer de ressource, effacer de table ou modifier l'infrastructure avant cette annonce.
- Ce kit seul ne contient ni le dépôt Terraform `infra/`, ni le dépôt applicatif/GitOps, ni les paramètres de l'environnement. Les responsables doivent renseigner leurs chemins et leur région dans leur terminal avant l'exercice. Les commandes AWS ci-dessous supposent AWS CLI v2 et une session déjà dirigée vers le bon compte/région ou vers LocalStack.

## 2. Composants et protection

| Composant | Donnée critique ? | Protection | Fréquence / rétention | Où est la copie |
|---|---|---|---|---|
| Table `orders` | Oui : commandes confirmées et état de traitement | DynamoDB PITR activé en continu, plus une sauvegarde native avant l'exercice | PITR à granularité à la seconde; fenêtre activée et limite de restauration à vérifier (jusqu'à 35 jours AWS). Sauvegarde manuelle avant le game day. Cible RPO : 5 min. | Sauvegarde DynamoDB du compte/région; ARN inscrit dans `backups/orders-j4-backup-arn.txt`. |
| Idempotence | Oui : empêche les doubles commandes | Si les clés sont dans `orders`, protection identique. Si elles sont dans une table séparée, activer PITR et sauvegarder cette table aussi. | Continue, avec une fenêtre de restauration couvrant l'incident. | Même compte/région, une sauvegarde par table; noms/ARN à consigner. |
| File `flashticket-orders` et DLQ | Messages en attente / en erreur | File durable avec rétention et DLQ configurées; ne pas purger pendant l'incident. Les messages déjà acquittés ne sont pas une sauvegarde des commandes : `orders` reste la source de vérité. | Vérifier les valeurs de rétention avant le game day; surveiller la profondeur et la DLQ pendant la reprise. | SQS dans le compte/région. Redrive de la DLQ seulement après correction et avec validation du responsable d'incident. |
| Fonctions Lambda et configuration | Code, versions, variables, triggers | Code versionné; infrastructure et configuration dans les dépôts applicatif/Terraform; état Terraform protégé et versionné dans le backend prévu. | À chaque changement déployé. Garder la version connue comme bonne. | Dépôts distants + backend Terraform; ne pas traiter le workspace local comme sauvegarde. |
| VM `ticketpdf` | Code et fichiers locaux éventuels | Recréer depuis le dépôt et l'image/configuration déclarés; sauvegarder les volumes persistants séparément si l'application y stocke des données. | À chaque release; snapshot/backup du volume selon le RPO si données persistantes. | Dépôt d'images, backend de sauvegarde des volumes, et configuration d'infra. |

Une sauvegarde native ponctuelle faite avant T0 **ne suffit pas** à tenir un RPO de 5 minutes pendant l'incident. La protection retenue pour `orders` est PITR continu, vérifié avant le game day; la sauvegarde native sert de point de retour indépendant. Sur LocalStack, vérifier que les deux commandes sont réellement prises en charge. Si PITR n'est pas disponible, il faut une sauvegarde automatisée au plus toutes les 5 minutes, et prouver le RPO; une sauvegarde lancée manuellement avant le test n'est pas un substitut.

## 3. Préparation obligatoire avant le game day

Dans Ubuntu/WSL, depuis la racine du dépôt. Remplacer les chemins par ceux des dépôts réellement clonés. Pour LocalStack, charger le `.env.example` du TD2; ne pas lancer de commandes contre AWS par erreur.

```bash
set -euo pipefail
cd ~/flashticket-td4-depart
source ~/flashticket-gitops/.env.example
export KIT="$HOME/flashticket-td4-depart"
export CHRONO_FILE="$KIT/chronologie.csv"
aws --version                         # doit afficher aws-cli/2.x
printf 'Endpoint : %s\n' "${AWS_ENDPOINT_URL:-AWS par défaut}"
aws dynamodb describe-table --table-name orders \
  --query 'Table.TableStatus' --output text
```

Le résultat de `describe-table` doit être `ACTIVE`. Vérifier qu'on cible le bon compte, endpoint et région avant tout appel qui modifie des ressources.

Contrôler aussi les paramètres de la file et le lien vers la DLQ sans modifier les messages :

```bash
QUEUE_URL="$(aws sqs get-queue-url --queue-name flashticket-orders \
  --query QueueUrl --output text)"
aws sqs get-queue-attributes --queue-url "$QUEUE_URL" \
  --attribute-names VisibilityTimeout MessageRetentionPeriod RedrivePolicy \
  --output json
```

Le `.env.example` et les dépôts applicatif/Terraform ne sont pas présents dans le dossier du kit actuellement ouvert; adapter leurs chemins avant de lancer ces commandes. Si le résumé d'endpoint affiche `AWS par défaut`, ne pas exécuter d'action modifiant l'état sans avoir confirmé le compte AWS et l'autorisation du formateur.

Activer et contrôler la restauration à un instant donné, puis créer le backup natif indiqué dans les slides :

```bash
aws dynamodb update-continuous-backups --table-name orders \
  --point-in-time-recovery-specification PointInTimeRecoveryEnabled=true
PITR_STATUS="$(aws dynamodb describe-continuous-backups --table-name orders \
  --query 'ContinuousBackupsDescription.PointInTimeRecoveryDescription.PointInTimeRecoveryStatus' \
  --output text)"
echo "PITR : $PITR_STATUS"
[ "$PITR_STATUS" = ENABLED ] || { echo "PITR non actif : ne pas lancer le game day" >&2; exit 1; }

mkdir -p backups
BACKUP_NAME="orders-j4-$(date -u +%Y%m%dT%H%M%SZ)"
aws dynamodb scan --table-name orders --select COUNT --output json \
  > backups/orders-j4-count-before.json
aws dynamodb create-backup --table-name orders --backup-name "$BACKUP_NAME" \
  --query 'BackupDetails.BackupArn' --output text \
  | tee "backups/orders-j4-backup-arn.txt"
```

Attendre que la sauvegarde soit `AVAILABLE` avant de commencer (arrêter si son état est autre que `CREATING` ou `AVAILABLE`) :

```bash
BACKUP_ARN="$(cat backups/orders-j4-backup-arn.txt)"
while :; do
  BACKUP_STATUS="$(aws dynamodb describe-backup --backup-arn "$BACKUP_ARN" \
    --query 'BackupDescription.BackupDetails.BackupStatus' --output text)"
  [ "$BACKUP_STATUS" = AVAILABLE ] && break
  [ "$BACKUP_STATUS" = CREATING ] || { echo "État de sauvegarde inattendu : $BACKUP_STATUS" >&2; exit 1; }
  sleep 5
done
echo "Backup prêt : $BACKUP_ARN"
```

Ne pas lancer le game day tant que le PITR n'est pas activé et que le backup n'est pas `AVAILABLE`. Enregistrer dans le rapport la région, l'endpoint, l'heure UTC, l'ARN et la fenêtre PITR. Pour toute table d'idempotence séparée, répéter ces étapes avec son vrai nom de table et garder son ARN.

Les appels `create-backup`, `update-continuous-backups`, `restore-table-to-point-in-time` et `restore-table-from-backup` dépendent des capacités de l'environnement. Si LocalStack ne les prend pas en charge, ne pas prétendre avoir une sauvegarde : choisir avant l'exercice une autre cible d'entraînement compatible ou faire valider par le formateur une procédure d'export/réimport et son test.

## 4. Procédure de reprise pendant l'exercice

### Rôles

- **Responsable d'incident** (désigné par le formateur) : décide du déclenchement, du point de restauration et de la remise en service; autorise les actions qui changent l'état.
- **Opérateur** : exécute les commandes, annonce chaque résultat et n'improvise pas de suppression/cutover.
- **Scribe** : note immédiatement les étapes et commentaires dans `chronologie.csv`; calcule ensuite MTTD, RTO et RPO.

### Étapes

1. **Détecter et marquer T0.** Le formateur annonce l'incident; le scribe le note sans délai. L'opérateur consulte l'alerte CloudWatch ou l'indicateur fourni pour le scénario, la santé des fonctions/API et la profondeur de la file. Ne pas confondre une erreur de l'environnement d'exercice avec une panne AWS réelle.

   ```bash
   "$KIT/scripts/chrono.sh" T0 "incident annoncé par le formateur"
   "$KIT/scripts/chrono.sh" detection "alerte reçue et confirmée"
   ```

2. **Décider.** Le responsable d'incident consigne le critère observé, les ressources touchées et l'impact. Restaurer si la table est supprimée/corrompue ou si l'application ne peut pas retrouver un état cohérent. Choisir un instant de restauration au plus proche de T0 mais antérieur à la corruption, à partir de la chronologie. Ne pas purger la file ni supprimer la table d'origine.

   ```bash
   "$KIT/scripts/chrono.sh" decision "restauration autorisée; motif et point choisi"
   ```

3. **Recréer les ressources manquantes.** Depuis le dépôt d'infrastructure/GitOps réellement utilisé, restaurer d'abord la configuration connue comme bonne et ne lancer `apply` qu'après revue du plan :

   ```bash
   terraform -chdir="$INFRA_DIR" plan
   # Après approbation par le responsable d'incident :
   terraform -chdir="$INFRA_DIR" apply
   ```

   `$INFRA_DIR` doit désigner le dépôt Terraform réel et le workspace/backend du bon environnement. Si l'infrastructure n'a pas été supprimée, ne pas appliquer un changement sans rapport. Noter la fin de la recréation :

   ```bash
   "$KIT/scripts/chrono.sh" ressources "terraform apply terminé et ressources prêtes"
   ```

4. **Restaurer `orders` en PITR.** Utiliser le dernier instant cohérent antérieur à la perte; le format demandé est UTC ISO 8601. DynamoDB restaure vers une nouvelle table, jamais par-dessus la table existante. Utiliser un nom de cible neuf même si `orders` a disparu : Terraform ou une autre action peut l'avoir recréée vide. Si la restauration des ressources a créé une table `orders` vide, s'assurer que la source PITR reste l'ancienne table et ne pas la confondre avec la nouvelle. Ne pas laisser Terraform remplacer la cible restaurée par une table vide. Garder les tables existantes, valider la copie, puis faire approuver le basculement de la configuration applicative vers la table restaurée.

   ```bash
   export RECOVERY_POINT_UTC="<instant UTC validé, format AAAA-MM-JJTHH:MM:SSZ>"
   export TARGET_TABLE="orders-recovered-$(date -u +%Y%m%dT%H%M%SZ)"
   aws dynamodb restore-table-to-point-in-time \
     --source-table-name orders \
     --target-table-name "$TARGET_TABLE" \
     --restore-date-time "$RECOVERY_POINT_UTC"
   aws dynamodb wait table-exists --table-name "$TARGET_TABLE"
   aws dynamodb describe-table --table-name "$TARGET_TABLE" \
     --query 'Table.TableStatus' --output text
   ```

   Si PITR est indisponible mais le backup natif est prêt, le responsable peut autoriser le fallback suivant vers une nouvelle table :

   ```bash
   BACKUP_ARN="$(cat backups/orders-j4-backup-arn.txt)"
   aws dynamodb restore-table-from-backup \
     --target-table-name "$TARGET_TABLE" \
     --backup-arn "$BACKUP_ARN"
   aws dynamodb wait table-exists --table-name "$TARGET_TABLE"
   ```

   Ce fallback ne tient le RPO de 5 minutes que si l'âge du backup au moment de la perte est inférieur ou égal à 5 minutes. Après restauration, comparer le nombre d'éléments au relevé avant incident et vérifier les commandes autour de T0; contrôler le compteur avec `aws dynamodb scan --table-name "$TARGET_TABLE" --select COUNT --output json`. Vérifier séparément les clés d'idempotence si elles sont stockées dans une autre table. Ne basculer le trafic qu'après cette validation. Inscrire l'heure et le point réellement restaurés :

   ```bash
   "$KIT/scripts/chrono.sh" donnees "table restaurée; cible=$TARGET_TABLE; point=$RECOVERY_POINT_UTC"
   ```

5. **Vérifier et remettre en service.** L'opérateur met à jour la configuration de la fonction pour pointer vers la table `orders-recovered-...` restaurée, re-déploie depuis le dépôt d'infrastructure, puis contrôle la configuration effective. Lancer ensuite le smoke test depuis le dépôt de l'application :

   ```bash
   cd "$APP_REPO"
   make smoke
   ```

   Le responsable d'incident confirme que les commandes sont lisibles/traitées, que les fonctions répondent, que les messages en attente progressent et que la DLQ n'augmente pas. Vérifier la file avant d'éventuellement redriver la DLQ; ne pas redriver aveuglément car cela peut rejouer des messages. Si `make smoke` échoue, la reprise n'est pas terminée et le responsable décide de corriger ou de revenir au déploiement connu comme bon.

   ```bash
   cd ~/flashticket-td4-depart
   "$KIT/scripts/chrono.sh" verification "make smoke vert; contrôles fonctionnels et file terminés"
   ORDERS_TABLE="$TARGET_TABLE" scripts/rpo.sh
   ```

   Pour observer le scénario pendant les 30 minutes, le responsable lance ou maintient la charge indiquée dans les slides depuis un terminal, avec une URL de test valide :

   ```bash
   cd ~/flashticket-td4-depart
   k6 run -e URL="$URL" loadtest/k6-gameday.js
   ```

   Démarrer la charge au moment prescrit par le formateur; le test envoie 10 requêtes/s pendant 30 minutes. Ne pas utiliser une URL de production non autorisée.

## 5. Rôles nominatifs à renseigner avant le test

| Rôle | Personne |
|---|---|
| Responsable d'incident | À désigner par l'équipe / formateur |
| Opérateur | À désigner par l'équipe |
| Scribe | À désigner par l'équipe |

Chaque rôle doit avoir accès à son terminal et connaître les dépôts et identifiants de test. L'opérateur ne partage pas de clés ou secrets dans `chronologie.csv` ou le rapport.

## 6. Critères de fin

La reprise est déclarée terminée uniquement si :

- `make smoke` réussit depuis le bon dépôt applicatif;
- les ressources attendues sont actives et les fonctions pointent vers les bonnes tables;
- les commandes restaurées sont vérifiées et la file/DLQ est sous contrôle;
- le scribe a noté `T0`, `detection`, `decision`, `ressources`, `donnees` et `verification`;
- `scripts/rpo.sh` affiche des mesures exploitables : MTTD, RTO inférieur ou égal à 30 minutes et RPO inférieur ou égal à 5 minutes.

Si une mesure est absente, négative ou impossible à calculer, ne pas la déclarer conforme : consigner le blocage et le signaler au formateur.
