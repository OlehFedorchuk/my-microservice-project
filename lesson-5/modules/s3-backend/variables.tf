variable "bucket_name" {
  description = "Ім'я S3-бакета для стейтів (має бути глобально унікальним)"
  type        = string
}

variable "table_name" {
  description = "Ім'я таблиці DynamoDB для блокування стейтів"
  type        = string
  default     = "terraform-locks"
}

variable "force_destroy" {
  description = "Дозволити видалення бакета разом з усіма об'єктами та версіями під час terraform destroy"
  type        = bool
  default     = true
}
