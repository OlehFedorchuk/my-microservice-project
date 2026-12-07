terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

provider "aws" { region = local.aws_region }

locals {
  aws_region             = "eu-west-2"
  cluster_name           = "django-eks"
  kubernetes_version     = "1.37"
  existing_vpc_name      = "Project-vpc"
  node_instance_types    = ["t3.small"]
  node_desired_size      = 2
  node_min_size          = 2
  node_max_size          = 4
  ecr_repository_name    = "django-app"
  terraform_state_bucket = "terraform-state-342998332104-lesson-7"
  terraform_lock_table   = "terraform-locks-lesson-7"
}

# Знайти VPC і приватні підмережі, уже наявні в акаунті AWS.
data "aws_vpc" "existing" {
  filter {
    name   = "tag:Name"
    values = [local.existing_vpc_name]
  }
}

data "aws_subnets" "private" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.existing.id]
  }

  filter {
    name   = "tag:Name"
    values = ["Project-subnet-private*"]
  }
}

data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.existing.id]
  }

  filter {
    name   = "tag:Name"
    values = ["Project-subnet-public*"]
  }
}

data "aws_route_tables" "private" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.existing.id]
  }

  filter {
    name   = "association.subnet-id"
    values = data.aws_subnets.private.ids
  }
}

# Приватні підмережі VPC не мали виходу до інтернету. NAT потрібен вузлам EKS,
# щоб вони могли завантажувати образи з ECR та отримувати оновлення.
resource "aws_eip" "eks_nat" {
  domain = "vpc"

  tags = {
    Name = "${local.cluster_name}-nat-eip"
  }
}

resource "aws_nat_gateway" "eks" {
  allocation_id = aws_eip.eks_nat.id
  subnet_id     = data.aws_subnets.public.ids[0]

  tags = {
    Name = "${local.cluster_name}-nat"
  }
}

resource "aws_route" "private_nat" {
  for_each = toset(data.aws_route_tables.private.ids)

  route_table_id         = each.value
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.eks.id
}

module "s3_backend" {
  source      = "./modules/s3-backend"
  bucket_name = local.terraform_state_bucket
  table_name  = local.terraform_lock_table
}

module "ecr" {
  source          = "./modules/ecr"
  repository_name = local.ecr_repository_name
}

module "eks" {
  source              = "./modules/eks"
  cluster_name        = local.cluster_name
  kubernetes_version  = local.kubernetes_version
  subnet_ids          = data.aws_subnets.private.ids
  node_instance_types = local.node_instance_types
  node_desired_size   = local.node_desired_size
  node_min_size       = local.node_min_size
  node_max_size       = local.node_max_size

  depends_on = [aws_route.private_nat]
}
