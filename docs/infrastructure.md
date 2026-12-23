# TaskFlow · базовая инфраструктура

Все ресурсы принадлежат одному корневому модулю в `terraform/`. Эта часть создаёт сеть, учётные записи и секреты. ВМ, ALB, PostgreSQL, очередь и бакеты добавляются на следующем этапе. Пока публичного URL нет. Платные ресурсы не нужны для теста с подменённым провайдером.

## Локальная проверка

Используйте Terraform CLI 1.11.4 и Bash. Провайдер [yandex-cloud/yandex 0.270.0](https://github.com/yandex-cloud/terraform-provider-yandex/tree/v0.270.0/docs/resources) закреплён в versions.tf. Команды запускаются из корня репозитория.

```bash
bash scripts/validate_infra.sh
```

Сценарий проверяет форматирование, устанавливает провайдер, выполняет validate и два теста. В тесте topology команда apply работает только с mock_provider и временным состоянием. Тест invalid_name должен отклонить недопустимое имя. Для init нужен интернет. Если Terraform Registry недоступен, включите [зеркало Yandex Cloud](https://yandex.cloud/ru/docs/terraform/quickstart) только для текущего терминала и повторите проверку.

```bash
export TF_CLI_CONFIG_FILE="$PWD/terraform/mirror.tfrc"
bash scripts/validate_infra.sh
```

После первого успешного init проверьте и сохраните в Git сгенерированный terraform/.terraform.lock.hcl. Никогда не добавляйте вместо него каталог .terraform. При работе на Mac с ARM и Linux для дополнения контрольных сумм через зеркало используйте команду из каталога terraform.

```bash
terraform providers lock -net-mirror=https://terraform-mirror.yandexcloud.net/ -platform=linux_amd64 -platform=darwin_arm64 -platform=windows_amd64 yandex-cloud/yandex
```

## Реальный план

Создайте отдельный учебный каталог с подключённым биллингом. Используйте [YC CLI](https://yandex.cloud/ru/docs/cli/quickstart) с профилем, который может создавать сеть и группы безопасности, сервисные аккаунты, статические ключи и секреты, записывать версии Lockbox и изменять привязки IAM в этом каталоге. Владелец каталога выдаёт эти полномочия до первого запуска. Не используйте для развёртывания учётную запись приложения. Не запускайте с отладочной трассировкой shell.

```bash
yc init
yc resource-manager cloud list
yc resource-manager folder list
yc config get cloud-id
yc config get folder-id
```

Убедитесь, что выбран именно учебный каталог. Значения можно передать через переменные окружения, как ниже, либо скопировать terraform.tfvars.example в terraform.tfvars и заменить оба ID. Файл tfvars имеет приоритет над TF_VAR. Не помещайте туда токены. Параметр prefix по умолчанию равен taskflow, для нескольких стендов нужны разные имена и независимые состояния.

```bash
cd terraform
umask 077
export YC_TOKEN="$(yc iam create-token)"
export TF_VAR_cloud_id="$(yc config get cloud-id)"
export TF_VAR_folder_id="$(yc config get folder-id)"
terraform init -input=false
terraform validate
terraform plan -input=false -out=foundation.tfplan
```

Проверьте каталог и перечень изменений. При чистом состоянии ожидаются 44 создаваемых ресурса, без обновлений и удалений. Следующие команды уже создают облачные ресурсы и могут повлечь расходы.

```bash
terraform apply foundation.tfplan
terraform output
yc vpc subnet list --folder-id "$TF_VAR_folder_id"
yc vpc security-group list --folder-id "$TF_VAR_folder_id"
yc vpc route-table list --folder-id "$TF_VAR_folder_id"
yc iam service-account list --folder-id "$TF_VAR_folder_id"
yc lockbox secret list --folder-id "$TF_VAR_folder_id"
terraform plan -input=false -detailed-exitcode
```

Повторный план без расхождений возвращает код 0. Код 2 означает изменения, код 1 означает ошибку. Если истёк IAM-токен, повторите экспорт YC_TOKEN. При работе с существующими ресурсами сохраняйте исходный state и каталог. Не применяйте план другого окружения.

## Сеть

| Подсети | Зоны | CIDR | Маршрут через NAT |
|---|---|---|---|
| alb-a, alb-b | ru-central1-a, ru-central1-b | 10.10.1.0/24, 10.10.2.0/24 | Нет |
| app-a, app-b | ru-central1-a, ru-central1-b | 10.10.11.0/24, 10.10.12.0/24 | Да |
| db-a | ru-central1-a | 10.10.21.0/24 | Нет |

Планируемый путь запроса — HTTP 80 на ALB, TCP 8080 на Flask и TLS 6432 на PostgreSQL. Вход на TCP 30080 разрешён только источнику loadbalancer_healthchecks. Проверка /health идёт от ALB на тот же порт 8080, что и запросы. Для backend разрешены DNS к адресам .2 обеих подсетей приложения, HTTP только к metadata 169.254.169.254, HTTPS наружу и NTP по UDP 123. Правила 443 и 123 ограничивают порт, но разрешают любой IPv4-адрес. Образы и пакеты нужно загружать по HTTPS. SSH не открыт.

При подключении будущих ресурсов явно указывайте только их группы безопасности. Не добавляйте группу по умолчанию. Отсутствие публичного IP задаётся в конфигурации ВМ и кластера, само по себе наличие приватной подсети этого не гарантирует.

## Кто имеет доступ

| Аккаунт | Права этой части | Назначение |
|---|---|---|
| ig | compute.editor и alb.editor в каталоге, iam.serviceAccounts.user на backend | Управление группой ВМ и целями ALB |
| backend | lockbox.payloadViewer на database, reader и publisher | Получение параметров приложения и worker |
| reader | Отдельный ключ в Lockbox | Чтение приватной истории после создания бакета |
| publisher | ymq.writer в каталоге | Отправка событий |
| trigger | ymq.reader в каталоге | Получение сообщений |
| function | lockbox.payloadViewer только на function | Ключ записи истории |

Роли уровня каталога распространяются и на другие его ресурсы. Используйте изолированный каталог. Права чтения образа, вызова функции и доступа к конкретному бакету добавляются вместе с соответствующими ресурсами. Контейнеры API и worker будут запускаться на одной ВМ, поэтому её аккаунт является общей границей доверия.

## Защита состояния

Пароль генерирует Lockbox. Ключи reader, publisher и function направляются в отдельные секреты через [output_to_lockbox](https://github.com/yandex-cloud/terraform-provider-yandex/blob/v0.270.0/docs/resources/iam_service_account_static_access_key.md). Приложение получает только ключ reader, worker получает publisher, функция получает function. В этой части Terraform не читает содержимое секретов. В state остаются идентификаторы ресурсов, версии ключей, названия полей, подсети и назначения ролей. Если в будущем прочитать payload обычным data source или передать пароль через обычный аргумент password, значение может попасть в state и сохранённый план. Флаг sensitive только скрывает вывод.

Держите локальный state, его резервные копии и планы на зашифрованном диске с доступом только владельцу. Для командной работы используйте отдельное приватное хранилище с шифрованием, версионированием, ограниченным IAM и блокировкой конкурентных записей. Не храните состояние в бакете статики или внутри удаляемого стенда. Удалите сохранённые планы после применения. Не публикуйте terraform show -json, дампы окружения и отладочные логи.

## Удаление

Выполняйте из того же каталога terraform с теми же переменными, доступами и состоянием. Проверьте перечень перед подтверждением. Удаление уничтожает также созданные ключи и секреты.

```bash
terraform plan -destroy
terraform destroy
terraform state list
unset YC_TOKEN TF_VAR_cloud_id TF_VAR_folder_id
```

После успешного удаления список ресурсов состояния пуст.
