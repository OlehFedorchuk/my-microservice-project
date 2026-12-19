variable "bucket_name" {
  description = "Назва S3-бакета для стану Terraform; має бути унікальною в AWS"
  type        = string
}

variable "table_name" {
  description = "Назва таблиці DynamoDB для блокування стану Terraform"
  type        = string
  default     = "terraform-locks"
}

variable "force_destroy" {
  description = "Дозволити видалити бакет разом із його об'єктами під час знищення ресурсу"
  type        = bool
  default     = false
}
