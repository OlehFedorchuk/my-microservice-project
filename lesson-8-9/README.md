# CI/CD для Django: Jenkins + Helm + Terraform + Argo CD

Terraform розгортає EKS, ECR, а також Jenkins і Argo CD через Helm. Jenkins збирає образ, пушить його в ECR і оновлює тег у Helm-чарті. Argo CD бачить зміну в Git і синхронізує застосунок у кластері.

- `my-microservice-project`: код Django (`django-docker/`), Terraform і `Jenkinsfile` (`lesson-8-9/`)
- `django-app-charts`: Helm-чарт `charts/django-app`, за ним стежить Argo CD

```text
git push → Jenkins (Kaniko + Git)
             1. build образу з django-docker/Dockerfile
             2. push в ECR (тег v1.0.<build>-<sha>)
             3. оновлення image.tag у django-app-charts → push у main
                  │
                  ▼
           Argo CD (auto-sync) → EKS: Deployment, Service, ConfigMap, HPA
```

## 1. Як застосувати Terraform

Потрібні: AWS CLI, Terraform, kubectl, GitHub PAT (classic) зі scope `repo`.

**1. Репозиторій з чартом** (один раз). Створіть порожній репозиторій `django-app-charts` на GitHub:

```sh
mkdir -p django-app-charts/charts
cp -r my-microservice-project/lesson-8-9/charts/django-app django-app-charts/charts/
cd django-app-charts
git init -b main && git add . && git commit -m "django-app Helm chart"
git remote add origin https://github.com/<github-user>/django-app-charts.git
git push -u origin main
```

**2. Змінні.**

```sh
cd ../my-microservice-project/lesson-8-9
cp terraform.tfvars.example terraform.tfvars   # заповніть github_*, app_repo_url, charts_repo_url
```

**3. Інфраструктура.** Блок `backend "s3"` у `backend.tf` закоментований:

```sh
terraform init
terraform apply -target=module.vpc -target=module.s3_backend -target=module.ecr -target=module.eks
terraform apply
```

**4. Стан у S3.** Розкоментуйте `backend "s3"` у `backend.tf`:

```sh
terraform init -migrate-state
```

**5. Secret і PostgreSQL.** Створіть `~/django-secrets.env` з `DJANGO_SECRET_KEY=...` і `POSTGRES_PASSWORD=...`:

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f k8s/postgres.yaml
```

## 2. Як перевірити Jenkins job

Jenkins не відкритий в інтернет. Відкрийте тунель в окремому терміналі й залиште його працювати:

```sh
kubectl -n jenkins port-forward svc/jenkins 8080:8080      # http://localhost:8080
eval "$(terraform output -raw jenkins_admin_password_command)"; echo   # пароль admin
```

Job `django-ci-cd` створюється автоматично. Збірку запускає коміт у `main` репозиторію `my-microservice-project`. Успішний білд: зелені етапи **Build & Push (Kaniko)** і **Update Helm chart**, у `django-app-charts` з'являється коміт `ci: django image tag -> ...`.

## 3. Як побачити результат в Argo CD

```sh
kubectl -n argocd port-forward svc/argocd-server 8081:80   # http://localhost:8081 (окремий термінал)
eval "$(terraform output -raw argocd_admin_password_command)"; echo   # пароль admin
kubectl -n argocd get applications       # django   Synced   Healthy
```

> **Перше розгортання на чистому акаунті:** ECR новий і порожній, тому поди `django` стоять у стані `ImagePullBackOff`, доки перша збірка Jenkins не запушить образ і не оновить тег у чарті. Це очікувано: після зеленого білда Argo CD сам розгорне образ, і поди стануть `Running`.

Застосунок у браузері:

```sh
kubectl -n django exec deployment/django -- python manage.py migrate
kubectl -n django exec -it deployment/django -- python manage.py createsuperuser
kubectl -n django get svc django         # http://<EXTERNAL-IP>/admin/
```

## Видалення

```sh
kubectl -n argocd delete application django
kubectl delete namespace django
# закоментуйте backend "s3" у backend.tf
terraform init -migrate-state
terraform destroy
```
