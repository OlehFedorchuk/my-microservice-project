# Таблиця DynamoDB для блокування стейтів (state locking)
resource "aws_dynamodb_table" "terraform_locks" {
  name         = var.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID" # Terraform очікує саме цей ключ

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = {
    Name        = var.table_name
    Environment = "lesson-5"
  }
}
