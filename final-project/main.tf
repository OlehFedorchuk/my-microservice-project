terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 5.0" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.35" }
    helm       = { source = "hashicorp/helm", version = "~> 3.0" }
    tls        = { source = "hashicorp/tls", version = "~> 4.0" }
    random     = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

locals {
  aws_region         = "eu-west-2"
  cluster_name       = "django-eks"
  kubernetes_version = "1.37"

  # Мережа: 3 публічні підмережі (NAT, LoadBalancer) і 3 приватні (вузли EKS, RDS)
  vpc_name           = "final-project-vpc"
  vpc_cidr_block     = "10.0.0.0/16"
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]
  availability_zones = ["eu-west-2a", "eu-west-2b", "eu-west-2c"]

  # t3.small замало: максимум 11 подів на вузол, а Jenkins + Argo CD + Kaniko
  # + Prometheus/Grafana + Django + системні поди потребують ~35 подів і ~6 ГБ RAM.
  # t3.medium недоступний на AWS Free Tier, тому беремо m7i-flex.large
  # (входить у Free Tier: 2 vCPU, 8 ГБ RAM, до 29 подів на вузол).
  node_instance_types = ["m7i-flex.large"]
  node_desired_size   = 2
  node_min_size       = 2
  node_max_size       = 4

  ecr_repository_name    = "django-app"
  terraform_state_bucket = "terraform-state-342998332104-final-project"
  terraform_lock_table   = "terraform-locks-final-project"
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
# Мережа, сховище стану, реєстр образів, кластер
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
  public_access_cidrs = var.cluster_public_access_cidrs

  depends_on = [module.vpc]
}

# Metrics Server: метрики CPU/пам'яті подів для HPA (автомасштабування Django)
resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = "3.14.0"

  depends_on = [module.eks]
}

# ---------------------------------------------------------------------------
# CI/CD: Jenkins збирає образ, Argo CD розгортає його в кластері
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

  # Secret з паролем до RDS має існувати до першої синхронізації Django
  depends_on = [module.eks, kubernetes_secret_v1.django]
}

# ---------------------------------------------------------------------------
# База даних для Django.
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
  # Пароль генерує Terraform і передає Django через Kubernetes Secret (нижче)
  password = random_password.db.result

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnet_ids
  # Доступ до порту 5432 лише з вузлів EKS (їхня Security Group), не з усієї VPC
  allowed_security_group_ids = [module.eks.cluster_security_group_id]

  max_connections = 100
  log_statement   = "ddl"
  work_mem        = 4096

  tags = { Project = "final-project" }
}

# ---------------------------------------------------------------------------
# Секрети Django: адреса й пароль RDS, SECRET_KEY.
# Чарт django-app підключає цей Secret через envFrom після ConfigMap, тому
# POSTGRES_HOST звідси має пріоритет над значенням у values.yaml чарта.
# ---------------------------------------------------------------------------
resource "random_password" "db" {
  length           = 24
  special          = true
  override_special = "!#%^*-_=+" # RDS не приймає / @ " і пробіл
}

resource "random_password" "django_secret_key" {
  length  = 50
  special = false
}

resource "kubernetes_namespace_v1" "django" {
  metadata { name = "django" }

  depends_on = [module.eks]
}

resource "kubernetes_secret_v1" "django" {
  metadata {
    name      = "django-secrets"
    namespace = kubernetes_namespace_v1.django.metadata[0].name
  }

  data = {
    POSTGRES_HOST     = module.rds.endpoint
    POSTGRES_PORT     = tostring(module.rds.port)
    POSTGRES_DB       = module.rds.db_name
    POSTGRES_USER     = module.rds.username
    POSTGRES_PASSWORD = random_password.db.result
    DJANGO_SECRET_KEY = random_password.django_secret_key.result
  }
}

# ---------------------------------------------------------------------------
# Моніторинг: Prometheus збирає метрики кластера, Grafana їх показує
# ---------------------------------------------------------------------------
module "monitoring" {
  source = "./modules/monitoring"

  namespace = "monitoring"

  depends_on = [module.eks]
}
