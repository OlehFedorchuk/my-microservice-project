terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 5.0" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.35" }
    helm       = { source = "hashicorp/helm", version = "~> 3.0" }
    tls        = { source = "hashicorp/tls", version = "~> 4.0" }
  }
}

locals {
  aws_region         = "eu-west-2"
  cluster_name       = "django-eks"
  kubernetes_version = "1.37"

  # Мережа з ДЗ-5/ДЗ-7
  vpc_name           = "lesson-5-vpc"
  vpc_cidr_block     = "10.0.0.0/16"
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]
  availability_zones = ["eu-west-2a", "eu-west-2b", "eu-west-2c"]

  # t3.small (ДЗ-7) замало: максимум 11 подів на вузол, а Jenkins + Argo CD + Kaniko
  # + Django + системні поди потребують ~25 подів і ~5 ГБ RAM.
  # t3.medium недоступний на AWS Free Tier, тому беремо m7i-flex.large
  # (входить у Free Tier: 2 vCPU, 8 ГБ RAM, до 29 подів на вузол).
  node_instance_types = ["m7i-flex.large"]
  node_desired_size   = 2
  node_min_size       = 2
  node_max_size       = 4

  ecr_repository_name    = "django-app"
  terraform_state_bucket = "terraform-state-342998332104-lesson-db-module"
  terraform_lock_table   = "terraform-locks-lesson-db-module"
}

provider "aws" { region = local.aws_region }

# Kubernetes і Helm підключаються до кластера, створеного модулем eks
data "aws_eks_cluster_auth" "this" {
  name = module.eks.cluster_name
}

provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
  token                  = data.aws_eks_cluster_auth.this.token
}

provider "helm" {
  kubernetes = {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    token                  = data.aws_eks_cluster_auth.this.token
  }
}

# ---------------------------------------------------------------------------
# Інфраструктура з ДЗ-7
# ---------------------------------------------------------------------------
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
  force_destroy = true
}

module "ecr" {
  source               = "./modules/ecr"
  ecr_name             = local.ecr_repository_name
  scan_on_push         = true
  image_tag_mutability = "IMMUTABLE" # Jenkins щоразу пушить новий унікальний тег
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

  depends_on = [module.vpc]
}

# Metrics Server для HPA (у ДЗ-7 ставився вручну через helm, тепер — Terraform)
resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"

  depends_on = [module.eks]
}

# ---------------------------------------------------------------------------
# ДЗ-8-9: Jenkins + Argo CD
# ---------------------------------------------------------------------------
module "jenkins" {
  source = "./modules/jenkins"

  cluster_name       = module.eks.cluster_name
  oidc_provider_arn  = module.eks.oidc_provider_arn
  oidc_provider_url  = module.eks.oidc_provider_url
  ecr_repository_arn = module.ecr.repository_arn
  ecr_repository_url = module.ecr.repository_url
  aws_region         = local.aws_region

  github_username   = var.github_username
  github_token      = var.github_token
  app_repo_url      = var.app_repo_url
  app_context_dir   = var.app_context_dir
  jenkinsfile_path  = var.jenkinsfile_path
  charts_repo_url   = var.charts_repo_url
  chart_values_path = "${var.chart_path}/values.yaml"

  depends_on = [module.eks]
}

module "argo_cd" {
  source = "./modules/argo_cd"

  namespace       = "argocd"
  charts_repo_url = var.charts_repo_url
  chart_path      = var.chart_path
  app_name        = "django"
  app_namespace   = "django"
  github_username = var.github_username
  github_token    = var.github_token

  depends_on = [module.eks]
}

# ---------------------------------------------------------------------------
# ДЗ: універсальний модуль бази даних.
# use_aurora = false → одна RDS-інстанс (Free Tier), true → Aurora-кластер + writer.
# ---------------------------------------------------------------------------
module "rds" {
  source = "./modules/rds"

  name           = "django-db"
  use_aurora     = var.use_aurora
  engine         = "postgres"
  engine_version = "17.10"
  # instance_class не задано: db.t3.micro для RDS, db.t4g.medium для Aurora
  multi_az = false

  db_name  = "django_db"
  username = "django_user"
  # password не задано: AWS згенерує його і збереже в Secrets Manager

  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = [module.vpc.vpc_cidr_block] # доступ лише зсередини VPC (зокрема з подів EKS)

  max_connections = 100
  log_statement   = "ddl"
  work_mem        = 4096

  tags = { Project = "lesson-db-module" }
}
