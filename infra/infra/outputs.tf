output "orders_queue_url" {
  description = "URL de la file SQS principale"
  value       = aws_sqs_queue.orders.url
}

output "orders_queue_arn" {
  description = "ARN de la file SQS principale"
  value       = aws_sqs_queue.orders.arn
}

output "orders_dlq_url" {
  description = "URL de la Dead Letter Queue"
  value       = aws_sqs_queue.orders_dlq.url
}

output "orders_dlq_arn" {
  description = "ARN de la Dead Letter Queue"
  value       = aws_sqs_queue.orders_dlq.arn
}

output "orders_table_name" {
  value = aws_dynamodb_table.orders.name
}

output "idempotency_table_name" {
  value = aws_dynamodb_table.idempotency.name
}

output "sales_stream_name" {
  value = aws_kinesis_stream.sales.name
}

output "sales_stream_arn" {
  value = aws_kinesis_stream.sales.arn
}

output "create_order_lambda_name" {
  value = aws_lambda_function.create_order.function_name
}

output "process_order_lambda_name" {
  value = aws_lambda_function.process_order.function_name
}

output "create_order_role_arn" {
  value = aws_iam_role.create_order.arn
}

output "process_order_role_arn" {
  value = aws_iam_role.process_order.arn
}

output "sqs_event_source_mapping_uuid" {
  description = "Identifiant du déclencheur SQS de process-order"
  value       = aws_lambda_event_source_mapping.orders_to_process.uuid
}
