variable "aws_region" {
  description = "Région AWS utilisée par LocalStack"
  type        = string
  default     = "eu-west-3"
}

variable "aws_access_key" {
  description = "Identifiant de test LocalStack"
  type        = string
  default     = "test"
}

variable "aws_secret_key" {
  description = "Secret de test LocalStack"
  type        = string
  default     = "test"
  sensitive   = true
}

variable "localstack_endpoint" {
  description = "Endpoint HTTP de LocalStack"
  type        = string
  default     = "http://localhost:4566"
}

variable "dlq_name" {
  type        = string
  description = "Nom de la file Dead Letter"
  default     = "flashticket-orders-dlq"
}

variable "orders_queue_name" {
  type        = string
  description = "Nom de la file SQS principale"
  default     = "flashticket-orders"
}

variable "max_receive_count" {
  type        = number
  description = "Nombre de réceptions avant redirection vers la DLQ"
  default     = 3
}

variable "sqs_visibility_timeout" {
  type        = number
  description = "Visibility timeout de la file principale, en secondes"
  default     = 60
}

variable "orders_table_name" {
  type        = string
  description = "Nom de la table DynamoDB des commandes"
  default     = "orders"
}

variable "idempotency_table_name" {
  type        = string
  description = "Nom de la table DynamoDB d'idempotence"
  default     = "idempotency"
}

variable "idempotency_ttl_attribute" {
  type        = string
  description = "Attribut TTL de la table d'idempotence"
  default     = "ttl"
}

variable "sales_stream_name" {
  type        = string
  description = "Nom du stream Kinesis"
  default     = "flashticket-sales"
}

variable "sales_stream_shard_count" {
  type        = number
  description = "Nombre de shards Kinesis"
  default     = 1
}

variable "create_order_function_name" {
  type        = string
  description = "Nom de la Lambda qui publie une commande"
  default     = "create-order"
}

variable "process_order_function_name" {
  type        = string
  description = "Nom de la Lambda qui traite une commande"
  default     = "process-order"
}

variable "create_order_runtime" {
  type        = string
  description = "Runtime de la Lambda create-order"
  default     = "nodejs20.x"
}

variable "process_order_runtime" {
  type        = string
  description = "Runtime de la Lambda process-order"
  default     = "python3.12"
}

variable "create_order_handler" {
  type        = string
  description = "Handler de la Lambda create-order"
  default     = "index.handler"
}

variable "process_order_handler" {
  type        = string
  description = "Handler de la Lambda process-order"
  default     = "handler.handler"
}

variable "create_order_zip_path" {
  type        = string
  description = "Chemin vers l'archive de déploiement Node.js, relatif à infra/"
  default     = "../create-order/create-order.zip"
}

variable "process_order_zip_path" {
  type        = string
  description = "Chemin vers l'archive de déploiement Python, relatif à infra/"
  default     = "../process-order-lambda.zip"
}

variable "lambda_timeout" {
  type        = number
  description = "Timeout des fonctions Lambda, en secondes"
  default     = 30
}

variable "lambda_memory_size" {
  type        = number
  description = "Mémoire des fonctions Lambda, en MB"
  default     = 256
}

variable "sqs_batch_size" {
  type        = number
  description = "Nombre maximum de messages par lot pour le déclencheur SQS"
  default     = 10
}
