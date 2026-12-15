terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

provider "aws" { region = local.aws_region }

locals {
  aws_region         = "eu-west-2"
  cluster_name       = "django-eks"
  kubernetes_version = "1.37"

  # Мережа з ДЗ-5: ті самі назва, CIDR і підмережі. Підставте свої значення з lesson-5.
  vpc_name           = "lesson-5-vpc"
  vpc_cidr_block     = "10.0.0.0/16"
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]
  availability_zones = ["eu-west-2a", "eu-west-2b", "eu-west-2c"]

  node_instance_types    = ["t3.small"]
  node_desired_size      = 2
  node_min_size          = 2
  node_max_size          = 4
  ecr_repository_name    = "django-app"
  terraform_state_bucket = "terraform-state-342998332104-lesson-7"
  terraform_lock_table   = "terraform-locks-lesson-7"
}

# VPC із ДЗ-5: підмережі, Internet Gateway, NAT Gateway і маршрути живуть у модулі.
module "vpc" {
  source = "./modules/vpc"

  vpc_name           = local.vpc_name
  vpc_cidr_block     = local.vpc_cidr_block
  public_subnets     = local.public_subnets
  private_subnets    = local.private_subnets
  availability_zones = local.availability_zones
  eks_cluster_name   = local.cluster_name
}

module "s3_backend" {
  source        = "./modules/s3-backend"
  bucket_name   = local.terraform_state_bucket
  table_name    = local.terraform_lock_table
  force_destroy = true # terraform destroy видаляє бакет разом з усіма версіями стану
}

module "ecr" {
  source               = "./modules/ecr"
  ecr_name             = local.ecr_repository_name
  scan_on_push         = true
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
}

module "eks" {
  source              = "./modules/eks"
  cluster_name        = local.cluster_name
  kubernetes_version  = local.kubernetes_version
  subnet_ids          = module.vpc.private_subnet_ids
  node_instance_types = local.node_instance_types
  node_desired_size   = local.node_desired_size
  node_min_size       = local.node_min_size
  node_max_size       = local.node_max_size

  # Вузлам потрібні NAT і маршрути (є в модулі vpc), щоб завантажувати образи.
  depends_on = [module.vpc]
}