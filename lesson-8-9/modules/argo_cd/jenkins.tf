# Назва файлу збережена відповідно до структури завдання.
# Тут описано Helm release для Argo CD та Helm release з Application/Repository.

# ---------------------------------------------------------------------------
# 1. Argo CD
# ---------------------------------------------------------------------------
resource "helm_release" "argo_cd" {
  name             = var.name
  namespace        = var.namespace
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.chart_version
  timeout          = 600

  values = [file("${path.module}/values.yaml")]
}

# ---------------------------------------------------------------------------
# 2. Applications + Repositories (локальний чарт ./charts)
# ---------------------------------------------------------------------------
resource "helm_release" "argo_apps" {
  name      = "${var.name}-apps"
  namespace = var.namespace
  chart     = "${path.module}/charts"

  values = [
    file("${path.module}/charts/values.yaml"),
    yamlencode({
      applications = [
        {
          name    = var.app_name
          project = "default"
          source = {
            repoURL        = var.charts_repo_url
            targetRevision = var.target_revision
            path           = var.chart_path
            helm = {
              valueFiles = ["values.yaml"]
            }
          }
          destination = {
            server    = "https://kubernetes.default.svc"
            namespace = var.app_namespace
          }
          syncPolicy = {
            automated = {
              prune    = true
              selfHeal = true
            }
            syncOptions = ["CreateNamespace=true"]
          }
        }
      ]
    })
  ]

  # Креденшели репозиторію (синтаксис Helm-провайдера 3.x: set — список об'єктів).
  # Токен передається через set_sensitive і не показується в plan.
  set = [
    {
      name  = "repositories[0].name"
      value = "charts-repo"
    },
    {
      name  = "repositories[0].url"
      value = var.charts_repo_url
    },
    {
      name  = "repositories[0].username"
      value = var.github_username
    },
  ]

  set_sensitive = [
    {
      name  = "repositories[0].password"
      value = var.github_token
    },
  ]

  depends_on = [helm_release.argo_cd]
}

data "kubernetes_service_v1" "argocd_server" {
  metadata {
    name      = "${var.name}-server"
    namespace = var.namespace
  }

  depends_on = [helm_release.argo_cd]
}
