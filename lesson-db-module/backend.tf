# Стан цього уроку зберігається в S3, а одночасне редагування блокується DynamoDB.
#
# Блок закоментований навмисно: на чистому акаунті бакета ще немає, тому
# перший `terraform apply` виконується з локальним станом. Після нього
# розкоментуйте блок і виконайте `terraform init -migrate-state` (див. README).
# Перед `terraform destroy` закоментуйте його знову.
terraform {
  # backend "s3" {
  #   bucket         = "terraform-state-342998332104-lesson-db-module"
  #   key            = "lesson-db-module/terraform.tfstate"
  #   region         = "eu-west-2"
  #   encrypt        = true
  #   dynamodb_table = "terraform-locks-lesson-db-module"
  # }
}
