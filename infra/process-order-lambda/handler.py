"""process-order : consomme un lot de messages SQS, de façon idempotente (corrigé)."""
import json
import os
import time

import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.client("dynamodb")
kinesis = boto3.client("kinesis")

TABLE_ORDERS = os.environ.get("TABLE_ORDERS", "orders")
TABLE_IDEMPOTENCY = os.environ.get("TABLE_IDEMPOTENCY", "idempotency")
STREAM_NAME = os.environ.get("STREAM_NAME", "flashticket-sales")
TTL_SECONDS = 24 * 3600


def log(level, msg, **fields):
    print(json.dumps({"level": level, "msg": msg, **fields}))


def reserve_key(order):
    """Réserve la clé d'idempotence. Renvoie (a_traiter, orderId_retenu)."""
    key = order["idempotencyKey"]
    try:
        dynamodb.put_item(
            TableName=TABLE_IDEMPOTENCY,
            Item={
                "pk": {"S": key},
                "status": {"S": "IN_PROGRESS"},
                "orderId": {"S": order["orderId"]},
                "ttl": {"N": str(int(time.time()) + TTL_SECONDS)},
            },
            ConditionExpression="attribute_not_exists(pk)",
        )
        return True, order["orderId"]
    except ClientError as exc:
        if exc.response["Error"]["Code"] != "ConditionalCheckFailedException":
            raise
    # Clé déjà vue : lire son état.
    item = dynamodb.get_item(TableName=TABLE_IDEMPOTENCY, Key={"pk": {"S": key}}, ConsistentRead=True)["Item"]
    if item["status"]["S"] == "DONE":
        return False, item["orderId"]["S"]  # vrai doublon : rien à refaire
    # IN_PROGRESS : un traitement précédent n'est pas allé au bout. On le termine avec l'orderId
    # déjà retenu (l'écriture est idempotente), sinon la commande serait perdue.
    return True, item["orderId"]["S"]


def process_message(order):
    process, order_id = reserve_key(order)
    if not process:
        log("info", "doublon ignoré", correlationId=order.get("correlationId"), orderId=order_id)
        return
    dynamodb.put_item(
        TableName=TABLE_ORDERS,
        Item={
            "orderId": {"S": order_id},
            "idempotencyKey": {"S": order["idempotencyKey"]},
            "eventId": {"S": order["eventId"]},
            "seats": {"N": str(order["seats"])},
            "email": {"S": order["email"]},
            "correlationId": {"S": order.get("correlationId", "")},
            "createdAt": {"S": order.get("createdAt", "")},
        },
    )
    kinesis.put_record(
        StreamName=STREAM_NAME,
        PartitionKey=order["eventId"],
        Data=json.dumps({"type": "OrderConfirmed", "orderId": order_id, "eventId": order["eventId"], "seats": order["seats"]}).encode(),
    )
    # DONE seulement à la fin du traitement.
    dynamodb.update_item(
        TableName=TABLE_IDEMPOTENCY,
        Key={"pk": {"S": order["idempotencyKey"]}},
        UpdateExpression="SET #s = :done",
        ExpressionAttributeNames={"#s": "status"},
        ExpressionAttributeValues={":done": {"S": "DONE"}},
    )
    log("info", "commande traitée", correlationId=order.get("correlationId"), orderId=order_id)


def handler(event, context):
    failures = []
    for record in event.get("Records", []):
        try:
            process_message(json.loads(record["body"]))
        except Exception as exc:  # noqa: BLE001
            log("error", "message en échec", messageId=record["messageId"], error=str(exc))
            failures.append({"itemIdentifier": record["messageId"]})
    return {"batchItemFailures": failures}
