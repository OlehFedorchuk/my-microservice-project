# ---------------------------------------------------------------------------
# Namespace + StorageClass (gp3 через EBS CSI)
# ---------------------------------------------------------------------------
resource "kubernetes_namespace_v1" "jenkins" {
  metadata {
    name = var.namespace
  }
}

resource "kubernetes_storage_class_v1" "ebs_sc" {
  metadata {
    name = "ebs-sc"
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type = "gp3"
  }
}

# ---------------------------------------------------------------------------
# IRSA: Service Account для Jenkins і його агентів (Kaniko) з правом push в ECR
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "jenkins_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "jenkins_kaniko" {
  name               = "${var.cluster_name}-jenkins-kaniko"
  assume_role_policy = data.aws_iam_policy_document.jenkins_assume.json
}

resource "aws_iam_role_policy" "jenkins_ecr_push" {
  name = "ecr-push"
  role = aws_iam_role.jenkins_kaniko.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:DescribeRepositories",
          "ecr:DescribeImages",
          "ecr:ListImages",
        ]
        Resource = var.ecr_repository_arn
      },
    ]
  })
}

resource "kubernetes_service_account_v1" "jenkins" {
  metadata {
    name      = var.service_account_name
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.jenkins_kaniko.arn
    }
  }
}

# Jenkins-контролеру потрібні права створювати поди агентів у своєму namespace
resource "kubernetes_role_v1" "jenkins_agents" {
  metadata {
    name      = "jenkins-agents"
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
  }

  rule {
    api_groups = [""]
    resources  = ["pods", "pods/exec", "pods/log", "persistentvolumeclaims", "events"]
    verbs      = ["create", "delete", "get", "list", "patch", "update", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["secrets"]
    verbs      = ["get"]
  }
}

resource "kubernetes_role_binding_v1" "jenkins_agents" {
  metadata {
    name      = "jenkins-agents"
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.jenkins_agents.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.jenkins.metadata[0].name
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
  }
}

# ---------------------------------------------------------------------------
# GitHub креденшели: монтуються в Jenkins і читаються JCasC
# ---------------------------------------------------------------------------
resource "kubernetes_secret_v1" "github" {
  metadata {
    name      = "github-credentials"
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
  }

  data = {
    username = var.github_username
    token    = var.github_token
  }
}

# ---------------------------------------------------------------------------
# Helm release Jenkins
# ---------------------------------------------------------------------------
resource "helm_release" "jenkins" {
  name       = "jenkins"
  namespace  = kubernetes_namespace_v1.jenkins.metadata[0].name
  repository = "https://charts.jenkins.io"
  chart      = "jenkins"
  version    = var.chart_version
  timeout    = 900

  values = [
    templatefile("${path.module}/values.yaml", {
      service_account   = kubernetes_service_account_v1.jenkins.metadata[0].name
      storage_class     = kubernetes_storage_class_v1.ebs_sc.metadata[0].name
      ecr_repository    = var.ecr_repository_url
      aws_region        = var.aws_region
      app_repo_url      = var.app_repo_url
      charts_repo_url   = var.charts_repo_url
      chart_values_path = var.chart_values_path
      app_context_dir   = var.app_context_dir
      jenkinsfile_path  = var.jenkinsfile_path
    })
  ]

  depends_on = [
    kubernetes_role_binding_v1.jenkins_agents,
    kubernetes_secret_v1.github,
  ]
}

data "kubernetes_service_v1" "jenkins" {
  metadata {
    name      = helm_release.jenkins.name
    namespace = helm_release.jenkins.namespace
  }
}
