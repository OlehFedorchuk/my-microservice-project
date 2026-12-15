# Django у Kubernetes на AWS (EKS, ECR, Helm)

Terraform створює VPC, EKS-кластер, ECR-репозиторій і S3-бекенд для стану. Helm-чарт розгортає Django з ConfigMap, Secret, Service типу `LoadBalancer` і HPA.

- **Регіон:** `eu-west-2`
- **Кластер:** `django-eks`, 2 вузли `t3.small` у приватних підмережах
- **Образ:** репозиторій ECR `django-app`, теги незмінні (`IMMUTABLE`), тому кожна нова версія потребує нового тегу

> EKS, вузли EC2 і NAT Gateway платні. Після перевірки виконайте розділ «Видалення ресурсів».

## Що створюється

| Компонент  | Опис                                                                                             |
| ---------- | ------------------------------------------------------------------------------------------------ |
| VPC        | Модуль `modules/vpc`: 3 публічні й 3 приватні підмережі, Internet Gateway, NAT Gateway, маршрути |
| EKS        | Кластер, IAM-ролі, група вузлів (модуль `modules/eks`)                                           |
| ECR        | Репозиторій `django-app` з політикою доступу й lifecycle-політикою                               |
| Backend    | S3-бакет і DynamoDB-таблиця для стану Terraform                                                  |
| Helm       | Deployment, ConfigMap, Service (LoadBalancer), HPA (2–6 подів, CPU 70%)                          |
| Kubernetes | Secret з паролями (створюється вручну), тимчасова PostgreSQL                                     |

## Структура

```text
lesson-7/
├── main.tf  backend.tf  outputs.tf
├── modules/
│   ├── s3-backend/
│   ├── vpc/
│   ├── ecr/
│   └── eks/
└── charts/django-app/
    ├── Chart.yaml
    ├── values.yaml
    └── templates/ (deployment, service, configmap, hpa)
```

## 1. Інструменти й AWS

```sh
brew install awscli terraform kubectl helm
brew install --cask docker
aws configure
aws sts get-caller-identity
```

Запустіть Docker Desktop і перевірте `docker info`. Облікові дані мають дозволяти створювати VPC, EKS, ECR, IAM, S3 і DynamoDB ресурси. Наявна VPC не потрібна: мережу створює Terraform.

## 2. Створіть інфраструктуру

Перейдіть у теку `lesson-7`.

1. У `main.tf` в `locals` задайте `terraform_state_bucket` з унікальною назвою, наприклад `terraform-state-<ID-акаунта>-lesson-7`. ID акаунта: `aws sts get-caller-identity --query Account --output text`.
2. Блок `backend "s3"` у `backend.tf` має бути **закоментований**: на чистому акаунті бакета ще немає.

```sh
terraform init
terraform fmt -recursive
terraform validate
terraform apply
```

## 3. Перенесіть стан у S3

1. У `backend.tf` розкоментуйте блок `backend "s3"`. Значення `bucket` і `dynamodb_table` мають збігатися з `main.tf`.
2. Виконайте:

```sh
terraform init -migrate-state
terraform plan
```

## 4. Підключіть kubectl

```sh
aws eks update-kubeconfig --region eu-west-2 --name django-eks
kubectl get nodes
```

## 5. Завантажте образ у ECR

У теці Django-проєкту має бути `.dockerignore` хоча б з рядками:

```text
.env*
.git
__pycache__
```

```sh
DJANGO_DIR="/шлях/до/django-docker"
REGION=eu-west-2
TAG=v1
ECR_URL="$(terraform output -raw ecr_repository_url)"

aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "${ECR_URL%%/*}"

docker build --platform linux/amd64 -t "$ECR_URL:$TAG" "$DJANGO_DIR"
docker push "$ECR_URL:$TAG"
```

Перевірка:

```sh
aws ecr describe-images --region eu-west-2 --repository-name django-app \
  --query 'imageDetails[].imageTags[]'
```

## 6. Створіть Secret

Несекретні змінні (`POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_HOST`, `POSTGRES_PORT`, `DEBUG`, `ALLOWED_HOSTS`) лежать у `charts/django-app/values.yaml` і потрапляють у ConfigMap `django-config`.

Паролі зберігайте в Secret. Створіть файл `~/django-secrets.env` **поза проєктом**:

```text
DJANGO_SECRET_KEY=довгий-випадковий-ключ
POSTGRES_PASSWORD=надійний-пароль
```

```sh
chmod 600 "$HOME/django-secrets.env"
kubectl create namespace django --dry-run=client -o yaml | kubectl apply -f -
kubectl -n django create secret generic django-secrets \
  --from-env-file="$HOME/django-secrets.env" \
  --dry-run=client -o yaml | kubectl apply -f -
```

## 7. Встановіть Metrics Server і Django

ConfigMap `django-config` створює саме Helm-чарт, тому його встановлюємо **перед** базою даних.

```sh
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
helm repo update
helm upgrade --install metrics-server metrics-server/metrics-server --namespace kube-system

helm upgrade --install django ./charts/django-app \
  --namespace django \
  --set image.repository="$ECR_URL" \
  --set image.tag="$TAG"
```

Поди Django можуть бути `0/1`, доки не запуститься база (крок 8). Це нормально.

## 8. Запустіть PostgreSQL

Якщо маєте власну базу, вкажіть її адресу в `POSTGRES_HOST` у `values.yaml`, повторіть `helm upgrade` і пропустіть крок. Інакше запустіть тимчасову базу в кластері. Вона бере змінні з ConfigMap `django-config` (з кроку 7) і Secret `django-secrets` (з кроку 6).

```sh
kubectl apply -f - <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: db
  namespace: django
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: db
  template:
    metadata:
      labels:
        app: db
    spec:
      containers:
        - name: postgres
          image: postgres:16
          ports:
            - containerPort: 5432
          envFrom:
            - configMapRef:
                name: django-config
            - secretRef:
                name: django-secrets
          readinessProbe:
            exec:
              command: ["sh", "-c", "pg_isready -U $POSTGRES_USER -d $POSTGRES_DB"]
            initialDelaySeconds: 5
            periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: db
  namespace: django
spec:
  selector:
    app: db
  ports:
    - port: 5432
      targetPort: 5432
YAML

kubectl -n django rollout status deployment/db --timeout=180s
kubectl -n django rollout status deployment/django --timeout=300s
```

База не має постійного диска: дані зникнуть разом із подом.

## 9. Перевірте й відкрийте застосунок

```sh
kubectl -n django get pods,svc,hpa
kubectl -n django get service django --watch
```

Міграції й адміністратор:

```sh
kubectl -n django exec deployment/django -- python manage.py migrate
kubectl -n django exec -it deployment/django -- python manage.py createsuperuser
```

Відкрийте `http://<EXTERNAL-IP>/admin/` (саме `http`). Корінь `/` повертає 404, бо в `urls.py` є лише маршрут `admin/`; проби готовності б'ють у `/admin/login/`. Якщо LoadBalancer не відповідає, зачекайте кілька хвилин.

HPA (CPU 70%, від 2 до 6 подів):

```sh
kubectl -n django get hpa
kubectl -n django top pods
```

Якщо HPA показує `<unknown>`, зачекайте 1-2 хвилини або перевірте Metrics Server: `kubectl -n kube-system get deployment metrics-server`.

## Видалення ресурсів

Спершу видаліть усе, що створив Kubernetes. Це важливо: LoadBalancer лежить усередині VPC, і поки він існує, `terraform destroy` не зможе видалити мережу.

```sh
helm uninstall django --namespace django
kubectl delete namespace django
helm uninstall metrics-server --namespace kube-system
```

Зачекайте 1-2 хвилини й переконайтеся, що LoadBalancer зник (результат має бути порожнім):

```sh
aws elb describe-load-balancers --region eu-west-2 --query 'LoadBalancerDescriptions[].LoadBalancerName'
```

Terraform не видалить бакет, який є його ж бекендом. Тому:

1. У `backend.tf` знову закоментуйте блок `backend "s3"`.
2. Виконайте:

```sh
terraform init -migrate-state
terraform destroy
```

`force_delete = true` у ECR і `force_destroy = true` в S3-бакеті дозволяють видалити репозиторій з образами й бакет з усіма версіями. Видаляється й VPC.

Перевірка:

```sh
terraform state list
aws eks list-clusters --region eu-west-2
aws ec2 describe-nat-gateways --region eu-west-2 --filter Name=state,Values=available \
  --query 'NatGateways[].NatGatewayId'
```

Усе має бути порожнім. Для нового розгортання повторіть кроки 2-3: спершу бекенд закоментований, після першого `apply` розкоментуйте його й виконайте `terraform init -migrate-state`.

## Де що налаштовується

| Що                                              | Де                              |
| ----------------------------------------------- | ------------------------------- |
| Регіон, CIDR і назва VPC, кластер, бакет, вузли | `main.tf` (`locals`)            |
| VPC, підмережі, NAT, маршрути                   | `modules/vpc/`                  |
| EKS, IAM-ролі, група вузлів                     | `modules/eks/`                  |
| Репозиторій ECR, політики                       | `modules/ecr/`                  |
| S3 і DynamoDB для стану                         | `modules/s3-backend/`           |
| Образ, порт, змінні ConfigMap, HPA              | `charts/django-app/values.yaml` |
| Kubernetes-маніфести                            | `charts/django-app/templates/`  |
