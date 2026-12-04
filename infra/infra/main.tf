# ---------------------------------------------------------------------------
# SQS : DLQ puis file principale avec redrive policy
# ---------------------------------------------------------------------------

resource "aws_sqs_queue" "orders_dlq" {
  name = var.dlq_name
}

resource "aws_sqs_queue" "orders" {
  name                       = var.orders_queue_name
  visibility_timeout_seconds = var.sqs_visibility_timeout

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.orders_dlq.arn
    maxReceiveCount     = var.max_receive_count
  })
}

# ---------------------------------------------------------------------------
# DynamoDB : commandes et idempotence
# ---------------------------------------------------------------------------

resource "aws_dynamodb_table" "orders" {
  name         = var.orders_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "orderId"

  attribute {
    name = "orderId"
    type = "S"
  }
}

resource "aws_dynamodb_table" "idempotency" {
  name         = var.idempotency_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"

  attribute {
    name = "pk"
    type = "S"
  }

  ttl {
    attribute_name = var.idempotency_ttl_attribute
    enabled        = true
  }
}

# ---------------------------------------------------------------------------
# Kinesis
# ---------------------------------------------------------------------------

resource "aws_kinesis_stream" "sales" {
  name        = var.sales_stream_name
  shard_count = var.sales_stream_shard_count
}

# ---------------------------------------------------------------------------
# IAM : documents d'approbation Lambda
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "create_order" {
  name               = "${var.create_order_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role" "process_order" {
  name               = "${var.process_order_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

# Politique create-order : correspond à create-order.json.
data "aws_iam_policy_document" "create_order" {
  statement {
    sid       = "PublishOrderToQueue"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.orders.arn]
  }
}

resource "aws_iam_role_policy" "create_order" {
  name   = "${var.create_order_function_name}-policy"
  role   = aws_iam_role.create_order.id
  policy = data.aws_iam_policy_document.create_order.json
}

# Politique process-order : permissions requises par le code Python.
# Elle reprend process-order.json et ajoute GetItem/UpdateItem pour
# l'idempotence ainsi que PutRecord pour publier dans Kinesis.
data "aws_iam_policy_document" "process_order" {
  statement {
    sid    = "ConsumeOrdersQueue"
    effect = "Allow"
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes"
    ]
    resources = [aws_sqs_queue.orders.arn]
  }

  statement {
    sid       = "WriteOrdersTable"
    effect    = "Allow"
    actions   = ["dynamodb:PutItem"]
    resources = [aws_dynamodb_table.orders.arn]
  }

  statement {
    sid    = "ManageIdempotency"
    effect = "Allow"
    actions = [
      "dynamodb:PutItem",
      "dynamodb:GetItem",
      "dynamodb:UpdateItem"
    ]
    resources = [aws_dynamodb_table.idempotency.arn]
  }

  statement {
    sid       = "PublishSalesEvent"
    effect    = "Allow"
    actions   = ["kinesis:PutRecord"]
    resources = [aws_kinesis_stream.sales.arn]
  }
}

resource "aws_iam_role_policy" "process_order" {
  name   = "${var.process_order_function_name}-policy"
  role   = aws_iam_role.process_order.id
  policy = data.aws_iam_policy_document.process_order.json
}

# ---------------------------------------------------------------------------
# Lambda functions
# ---------------------------------------------------------------------------

resource "aws_lambda_function" "create_order" {
  function_name    = var.create_order_function_name
  role             = aws_iam_role.create_order.arn
  runtime          = var.create_order_runtime
  handler          = var.create_order_handler
  filename         = var.create_order_zip_path
  source_code_hash = filebase64sha256(var.create_order_zip_path)
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory_size

  environment {
    variables = {
      QUEUE_URL = aws_sqs_queue.orders.url
    }
  }

  depends_on = [aws_iam_role_policy.create_order]
}

resource "aws_lambda_function" "process_order" {
  function_name    = var.process_order_function_name
  role             = aws_iam_role.process_order.arn
  runtime          = var.process_order_runtime
  handler          = var.process_order_handler
  filename         = var.process_order_zip_path
  source_code_hash = filebase64sha256(var.process_order_zip_path)
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory_size

  environment {
    variables = {
      TABLE_ORDERS      = aws_dynamodb_table.orders.name
      TABLE_IDEMPOTENCY = aws_dynamodb_table.idempotency.name
      STREAM_NAME       = aws_kinesis_stream.sales.name
    }
  }

  depends_on = [aws_iam_role_policy.process_order]
}

# ---------------------------------------------------------------------------
# Lien SQS -> Lambda process-order
# ---------------------------------------------------------------------------

resource "aws_lambda_event_source_mapping" "orders_to_process" {
  event_source_arn = aws_sqs_queue.orders.arn
  function_name    = aws_lambda_function.process_order.arn
  batch_size       = var.sqs_batch_size
  enabled          = true

  function_response_types = ["ReportBatchItemFailures"]
}
