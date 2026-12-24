# Развёртывание TaskFlow в Yandex Cloud

## Локальная проверка

Используйте Terraform CLI 1.11.4 и Bash. Провайдер [yandex-cloud/yandex 0.270.0](https://github.com/yandex-cloud/terraform-provider-yandex/tree/v0.270.0/docs/resources) закреплён в versions.tf. Команды запускаются из корня репозитория.

```bash
bash scripts/validate_infra.sh
```

Сценарий проверяет форматирование, устанавливает провайдер, выполняет validate и четыре теста. Тест alert_drill проверяет включение маршрута для демонстрации 503. В тестах topology и release команда apply работает только с mock_provider и временным состоянием. Тест invalid_name должен отклонить недопустимое имя. Для init нужен интернет. Если Terraform Registry недоступен, включите [зеркало Yandex Cloud](https://yandex.cloud/ru/docs/terraform/quickstart) только для текущего терминала и повторите проверку.

```bash
export TF_CLI_CONFIG_FILE="$PWD/terraform/mirror.tfrc"
bash scripts/validate_infra.sh
```

В Git включён terraform/.terraform.lock.hcl с контрольными суммами для Linux x86-64, Mac ARM64 и Windows x86-64. Каталог .terraform не добавляйте. Если при обновлении провайдера нужно дополнить контрольные суммы через зеркало, используйте команду из каталога terraform.

```bash
terraform providers lock -net-mirror=https://terraform-mirror.yandexcloud.net/ -platform=linux_amd64 -platform=darwin_arm64 -platform=windows_amd64 yandex-cloud/yandex
```

## Сеть

| Подсети | Зоны | CIDR | Маршрут через NAT |
|---|---|---|---|
| alb-a, alb-b | ru-central1-a, ru-central1-b | 10.10.1.0/24, 10.10.2.0/24 | Нет |
| app-a, app-b | ru-central1-a, ru-central1-b | 10.10.11.0/24, 10.10.12.0/24 | Да |
| db-a | ru-central1-a | 10.10.21.0/24 | Нет |

Путь запроса — HTTP 80 на ALB, TCP 8080 на Flask и TLS 6432 на PostgreSQL. Вход на TCP 30080 разрешён только источнику loadbalancer_healthchecks. Проверка /health идёт от ALB на тот же порт 8080, что и запросы. Для backend разрешены DNS к адресам .2 обеих подсетей приложения, HTTP только к metadata 169.254.169.254, HTTPS наружу и NTP по UDP 123. Правила 443 и 123 ограничивают порт, но разрешают любой IPv4-адрес. Образы и пакеты нужно загружать по HTTPS. SSH не открыт.

ВМ и хост PostgreSQL не получают публичных IP. Вернуть доступ к истории удалённой задачи можно через API по идентификатору, пока сохраняются индекс outbox и объекты.


## Подготовка каталога

Используйте Bash, Python 3.12, Git, [YC CLI](https://yandex.cloud/ru/docs/cli/quickstart), Docker с Buildx и Terraform 1.11.4. Для Windows используйте WSL2. Запускайте команды в корне клона. Нужен изолированный каталог с биллингом. Создание ресурсов и хранение данных тарифицируются. Публичный HTTP-стенд без авторизации предназначен только для учебных данных.

1. В консоли Yandex Cloud выберите облако, создайте отдельный каталог. Проверьте квоты на ALB в двух зонах, NAT, внешние адреса, Managed PostgreSQL и ВМ с учётом одной дополнительной ВМ при обновлении.
2. Выполните `yc init`, войдите под учётной записью оператора и выберите этот каталог. Оператор должен иметь права управления всеми сервисами проекта, назначения ролей, создания сервисных аккаунтов и ключей, чтения пароля Lockbox, загрузки Docker-образов и управления бакетами. Для учебного каталога допустим администратор каталога на время развёртывания. Не назначайте эти права приложению.
3. Для Terraform создайте отдельный сервисный аккаунт оператора очередей в этом же каталоге, выдайте ему `ymq.admin`. Создайте [статический ключ](https://yandex.cloud/ru/docs/iam/operations/sa/create-access-key) и сохраните обе части в отдельном секрете Lockbox с полями `access_key` и `secret_key`. Для защиты от случайного удаления создавайте этот секрет вне управляемых Terraform ресурсов. Сохраните его ID. Не используйте ключи приложения или другого каталога.

```bash
umask 077
export TF_VAR_cloud_id="$(yc config get cloud-id)"
export TF_VAR_folder_id="$(yc config get folder-id)"
export YC_TOKEN="$(yc iam create-token)"
printf 'Cloud %s, folder %s\n' "$TF_VAR_cloud_id" "$TF_VAR_folder_id"
read -r -p 'ID секрета оператора очередей: ' YMQ_SECRET_ID
export YC_MESSAGE_QUEUE_ACCESS_KEY="$(yc lockbox payload get --id "$YMQ_SECRET_ID" --key access_key)"
export YC_MESSAGE_QUEUE_SECRET_KEY="$(yc lockbox payload get --id "$YMQ_SECRET_ID" --key secret_key)"
```

Команды не должны выполняться с `set -x`. Повторяйте экспорт токена при истечении срока действия. Для собственного префикса скопируйте terraform/terraform.tfvars.example в terraform/terraform.tfvars, замените ID и prefix. Скрипт явно передаёт ID из окружения с приоритетом над файлом. Не меняйте каталог или prefix в рамках одного состояния.

## Шаг 1. Подготовка и публикация

```bash
bash scripts/deploy.sh plan-bootstrap
bash scripts/deploy.sh bootstrap
bash scripts/deploy.sh publish
```

Проверьте план до подтверждения apply. Bootstrap создаёт VPC, NAT, группы безопасности, сервисные аккаунты, секреты, два бакета и [Cloud Registry](https://yandex.cloud/ru/docs/cloud-registry/quickstart/docker). Уникальность бакетов обеспечивается ID сети. Публикуются только style.css, app.js, logo.svg с явными MIME-типами. Публичное чтение и листинг истории отключены.

Publish собирает linux/amd64, отправляет образ в реестр проекта, проверяет манифест по digest и сохраняет ссылку в terraform/.taskflow-release. Сохраните этот файл вместе с состоянием. Ссылка не содержит паролей. Используйте `publish` также для обновлений. Если исходный Docker-контекст использует специальный Buildx builder, убедитесь, что для изолированной конфигурации Docker доступна сборка linux/amd64.

## Шаг 2. Запуск приложения

```bash
bash scripts/deploy.sh plan
bash scripts/deploy.sh apply
bash scripts/deploy.sh check
terraform -chdir=terraform output -raw application_url
```

Скрипт собирает ZIP из двух файлов, получает пароль из Lockbox и передаёт его во временную переменную db_password для write-only аргумента password_wo. Проверяйте список изменений каждого apply. Не используйте image_digest=bootstrap для обновления работающего стенда. Это исключит ресурсы приложения из конфигурации и запланирует удаление БД.

* PostgreSQL 16 использует один хост c3-c2-m4 с 16 ГБ SSD. Отказ хоста БД временно нарушит работу обоих экземпляров API.
* В группе две ВМ standard-v3 с Ubuntu 24.04, 2 vCPU с гарантией 20%, 2 ГБ RAM и диском 20 ГБ HDD. Cloud-init настраивает systemd. Установщик использует HTTPS, получает IAM-токен из metadata и загружает образ по digest. API при старте применяет Alembic с блокировкой PostgreSQL. Внешних IP у ВМ нет.
* Маршруты /api/ и / ведут на Flask. Проверка /health выполняется каждые 5 секунд. CSS, JS и SVG браузер загружает напрямую через HTTPS из Object Storage.
* Триггер передаёт функции Python 3.12 по одному событию. Таймаут функции 30 секунд, таймаут видимости 90 секунд, maxReceiveCount равен 5. Недоставленные сообщения переходят в DLQ со сроком хранения 14 суток.

## Мониторинг

После полного apply откройте [инструкцию по Monium](monitoring.md). Аккаунт probe читает состояния ALB с ролью alb.viewer. Роль monium.metrics.writer выдана probe и backend в каталоге проекта для записи пользовательских метрик. Таймер вызывает функцию от имени trigger. Скрипт упаковки дополнительно создаёт probe.zip. Показатели памяти и диска передаёт системный таймер на ВМ. Включение сбора на ранее созданных ВМ изменит их шаблон и может запустить замену экземпляров. Проверьте план и квоты.

## Проверка после запуска

```bash
URL=$(terraform -chdir=terraform output -raw application_url)
yc compute instance-group list-instances "$(terraform -chdir=terraform output -raw instance_group_id)"
for i in {1..20}; do curl -fsS "$URL/api/version"; done
TASKFLOW_URL="$URL" python3 scripts/check_history.py
terraform -chdir=terraform output bucket_names
bash scripts/deploy.sh plan
```

В списке ожидаются две ВМ в разных зонах. Проверьте в консоли ALB целевую группу и два здоровых адреса. Повторные запросы позволяют увидеть идентификаторы экземпляров, распределение между ними не обязано быть равномерным. Скрипт создаёт, меняет и удаляет свою задачу, затем ожидает PASS и три события. Проверьте также Network в браузере, JSON в приватном бакете и журнал вызовов функции. При ошибке 503 проверьте здоровье бэкендов, доступ к БД и настройки секретов. Если в истории pending, проверьте очередь, DLQ и функцию. При проверке AWS-совместимых API различайте ключ оператора и три независимых ключа рабочих процессов.

## Права и состояние

| Аккаунт | Назначение |
|---|---|
| ig | compute.editor и alb.editor в каталоге, iam.serviceAccounts.user на backend |
| probe | alb.viewer и monium.metrics.writer в каталоге проекта |
| backend | monium.metrics.writer, чтение образов своего реестра, секретов базы, reader и publisher |
| reader | storage.viewer на приватном бакете |
| publisher | ymq.writer в каталоге |
| trigger | ymq.reader и functions.functionInvoker для обеих функций |
| function | storage.uploader на бакете истории и доступ к собственному секрету |

Lockbox генерирует пароль БД и принимает ключи через [output_to_lockbox](https://github.com/yandex-cloud/terraform-provider-yandex/blob/v0.270.0/docs/resources/iam_service_account_static_access_key.md). В cloud-init находятся ID секретов и параметры подключения. На хосте файлы API и worker хранятся отдельно в закрытом каталоге /run/taskflow и монтируются только для чтения. Контейнеры разделяют одну ВМ и её сервисный аккаунт. Для ротации пароля согласуйте новую версию секрета с увеличением password_wo_version и перезапуском процессов. Простая замена секрета не меняет пароль в БД.

Terraform сохраняет идентификаторы и версии ресурсов, конфигурацию сети, привязки IAM, адрес БД, метаданные ВМ и ссылку на образ. Аргумент password_wo и временная переменная предназначены для исключения пароля из state и планов. Не считайте состояние публичным. Храните его на зашифрованном диске с доступом владельца, делайте защищённые резервные копии. Для командной работы используйте отдельное приватное хранилище с блокировкой, шифрованием и версиями. Не публикуйте state, tfvars, планы, вывод env, подробные логи провайдера и содержимое Lockbox.

## Удаление стенда

Сначала сохраните нужные данные. У обоих бакетов включён force_destroy. Подтверждение уничтожит объекты истории, базу, очереди, секреты и управляемые ресурсы стенда. Используйте исходные состояние, .taskflow-release и окружение оператора.

```bash
bash scripts/deploy.sh destroy
terraform -chdir=terraform state list
```

Скрипт запускает terraform destroy со стандартным подтверждением. Если удаление реестра блокируют оставшиеся артефакты, откройте только реестр этого проекта и [удалите его артефакты](https://yandex.cloud/ru/docs/cloud-registry/operations/artifacts/delete). Если после частичного удаления уже нет секрета БД и остался только реестр, проверьте `terraform -chdir=terraform state list` и завершите удаление командой `terraform -chdir=terraform destroy -var=image_digest=bootstrap`. Не используйте для этой операции apply.

Проверьте пустой state и отсутствие платных ресурсов в консоли. После завершения удалите созданные вручную ключ, секрет и аккаунт оператора очередей, если они больше не нужны.

```bash
unset YC_TOKEN TF_VAR_cloud_id TF_VAR_folder_id YC_MESSAGE_QUEUE_ACCESS_KEY YC_MESSAGE_QUEUE_SECRET_KEY YMQ_SECRET_ID
```
