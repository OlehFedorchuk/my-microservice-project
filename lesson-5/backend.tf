# ВАЖЛИВО: при першому запуску цей блок треба закоментувати,
# бо S3-бакет і таблиця DynamoDB ще не існують. Детальніше — у README.md.
terraform {
  backend "s3" {
    bucket         = "terraform-state-lesson-5" 
    key            = "lesson-5/terraform.tfstate"
    region         = "eu-west-2"
    dynamodb_table = "terraform-locks"
    encrypt        = true
  }
}
