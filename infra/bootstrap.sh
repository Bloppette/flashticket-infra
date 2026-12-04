#!/usr/bin/env bash
# Création des ressources du TD2 en ligne de commande (reprises en Terraform au jour 3).
# Variable AWS_CMD : "aws" par défaut.
set -euo pipefail
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:4566}" AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}" AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-eu-west-3}"
AWS="${AWS_CMD:-aws --endpoint-url $AWS_ENDPOINT_URL}"   # --endpoint-url explicite : l'AWS CLI v1 ignore AWS_ENDPOINT_URL pour SQS

# Files : la DLQ d'abord, puis la file principale qui y renvoie après 3 réceptions.
DLQ_URL=$($AWS sqs create-queue --queue-name flashticket-orders-dlq --query QueueUrl --output text)
DLQ_ARN=$($AWS sqs get-queue-attributes --queue-url "$DLQ_URL" \
  --attribute-names QueueArn --query Attributes.QueueArn --output text)

# RedrivePolicy est un JSON dans un JSON : d'où les échappements.
REDRIVE="{\\\"deadLetterTargetArn\\\":\\\"$DLQ_ARN\\\",\\\"maxReceiveCount\\\":\\\"3\\\"}"
ATTRS="{\"VisibilityTimeout\":\"60\",\"RedrivePolicy\":\"$REDRIVE\"}"
$AWS sqs create-queue --queue-name flashticket-orders --attributes "$ATTRS" >/dev/null

# Tables : facturation à l'usage, une clé de hachage chacune.
$AWS dynamodb create-table --table-name orders \
  --attribute-definitions AttributeName=orderId,AttributeType=S \
  --key-schema AttributeName=orderId,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST >/dev/null
$AWS dynamodb create-table --table-name idempotency \
  --attribute-definitions AttributeName=pk,AttributeType=S \
  --key-schema AttributeName=pk,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST >/dev/null
# Expiration automatique des clés d'idempotence (champ ttl, en secondes epoch).
$AWS dynamodb update-time-to-live --table-name idempotency \
  --time-to-live-specification Enabled=true,AttributeName=ttl >/dev/null

# Flux d'événements.
$AWS kinesis create-stream --stream-name flashticket-sales --shard-count 1

echo "Ressources créées."
