output "vpc_id" {
  description = "Ідентифікатор VPC"
  value       = aws_vpc.main.id
}

output "vpc_cidr_block" {
  description = "CIDR-блок VPC"
  value       = aws_vpc.main.cidr_block
}

output "public_subnet_ids" {
  description = "Ідентифікатори публічних підмереж"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "Ідентифікатори приватних підмереж"
  value       = aws_subnet.private[*].id
}

output "internet_gateway_id" {
  description = "Ідентифікатор Internet Gateway"
  value       = aws_internet_gateway.main.id
}

output "nat_gateway_id" {
  description = "Ідентифікатор NAT Gateway"
  value       = aws_nat_gateway.main.id
}

output "public_route_table_id" {
  description = "Ідентифікатор публічної таблиці маршрутів"
  value       = aws_route_table.public.id
}

output "private_route_table_id" {
  description = "Ідентифікатор приватної таблиці маршрутів"
  value       = aws_route_table.private.id
}
