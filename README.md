# devsecops-pr13

Учебный проект по DevSecOps и Infrastructure as Code. GitHub Actions проверяет Terraform, отслеживаемые файлы и Python-зависимости при Pull Request к `main` и push в `main`.

| Задание | Что выполняет |
| --- | --- |
| `iac-scan` | `checkov -d . --framework terraform --compact --skip-download` |
| `secret-scan` | `python scripts/secret_gate.py` с `detect-secrets` и проверкой JSON `results` |
| `dependency-scan` | `pip-audit -r requirements.txt` |

Рабочий процесс находится в `.github/workflows/security.yml`. Для ветки `main` предусмотрены обязательный Pull Request, одно одобрение, сброс устаревших одобрений и три обязательных статуса из таблицы. Применение защиты ветки выполняется в настройках GitHub после первого запуска проверок.

## Terraform

`secure/secure.tf` рассчитан на Terraform 1.11 или новее и провайдер AWS 6.x. Входные параметры указывают на существующие VPC, приватную подсеть приложения, приватную группу подсетей RDS в двух зонах, профиль IAM для EC2, роль мониторинга RDS, KMS-ключ, AMI, целевую группу и группу безопасности публичного ALB. На ALB нужны публичный HTTPS и разрешённый выход TCP 443 к группе приложения. Целевая группа использует HTTPS на 443, а AMI должна содержать приложение или механизм его установки и запуска. Приватные сервисные endpoints должны быть доступны в `10.0.0.0/16`.

Журналы доступа S3 доставляются в существующий закрытый бакет с SSE-S3 в том же аккаунте и регионе. Его политика должна разрешать `s3:PutObject` сервису `logging.s3.amazonaws.com` только для нужного префикса и исходного бакета. Конфигурация включает публикацию событий S3 в EventBridge, обработку событий следует настроить в существующем контуре мониторинга. Пароль RDS устанавливается через `password_wo`, при ротации увеличивается `db_password_version`.

Для лабораторной достаточно `terraform -chdir=secure init -backend=false` и `terraform -chdir=secure validate`. Эти команды загружают схему провайдера и проверяют конфигурацию. Облачное развёртывание в рамках работы отсутствует.

## OPA

`policy/security.rego` принимает нормализованный JSON. `ingress` содержит CIDR, протокол и границы портов. В `buckets` значение `public_block` истинно, когда у бакета включены все четыре флага блокировки. Для оценки используйте OPA версии 1.x.

```sh
opa check --strict policy/security.rego
opa eval -f pretty -d policy/security.rego -i policy/example-denied.json data.iac.security.deny
opa eval -f pretty -d policy/security.rego -i policy/example-allowed.json data.iac.security.deny
```

Первый пример даёт отказы, второй — пустой набор. Политики пока запускаются отдельно от трёх заданий CI.

[Открыть блокнот в Google Colab](https://colab.research.google.com/github/MaxEsp07/devsecops-pr13/blob/colab/pr13.ipynb)

Проверка исправленной версии выполняется в учебном Pull Request.
