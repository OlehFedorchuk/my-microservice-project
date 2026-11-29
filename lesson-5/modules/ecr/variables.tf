variable "ecr_name" {
  description = "Ім'я ECR-репозиторію"
  type        = string
}

variable "scan_on_push" {
  description = "Автоматично сканувати образи на вразливості під час push"
  type        = bool
  default     = true
}

variable "image_tag_mutability" {
  description = "Чи можна перезаписувати теги образів: MUTABLE або IMMUTABLE"
  type        = string
  default     = "MUTABLE"

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.image_tag_mutability)
    error_message = "image_tag_mutability має бути MUTABLE або IMMUTABLE."
  }
}

variable "force_delete" {
  description = "Дозволити видалення репозиторію разом з образами під час terraform destroy"
  type        = bool
  default     = true
}
