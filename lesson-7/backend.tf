# Стан уроку 7 зберігається в S3, а одночасне редагування блокується DynamoDB.
terraform {
  backend "s3" {
    bucket         = "terraform-state-342998332104-lesson-7"
    key            = "lesson-7/terraform.tfstate"
    region         = "eu-west-2"
    encrypt        = true
    dynamodb_table = "terraform-locks-lesson-7"
  }
}
