# TaskFlow · трекер задач в Yandex Cloud

## Передача проекта и защита

Для нового стенда достаточно клона и собственных доступов к Yandex Cloud. Не запрашивайте чужие ключи, файлы состояния или .env. Облачный запуск платный. До первого развёртывания проверены локальный сценарий и Terraform с имитацией провайдера. Работу сервисов в конкретном каталоге и доставку письма нужно подтвердить отдельно.

```bash
git clone https://github.com/Roman-A-Kravchenko/yandex-cloud-taskflow.git
cd yandex-cloud-taskflow
git rev-parse HEAD
```

1. Оцените [бюджет и порядок проверки](docs/handoff.md). Для знакомства без облака перейдите к разделу «Запуск».
2. Для облака пройдите [подготовку, публикацию и запуск](docs/infrastructure.md) по порядку. Локальный Compose для этого не нужен.
3. Подключите [уведомления Monium](docs/monitoring.md), выполните [восемь проверок](docs/handoff.md) и удалите учебный стенд по инструкции.

### Карта репозитория

| Путь | Содержимое |
|---|---|
| app/, static/ | Flask, шаблон страницы, CSS, JS и SVG |
| migrations/, alembic.ini | Схема PostgreSQL |
| container_start.py, wsgi.py, worker.py | Запуск, HTTP и отправка событий |
| history_writer/, monitoring/ | Обработка очереди и проверка доступности |
| Dockerfile, docker-compose.yml | Сборка и локальный стенд |
| terraform/ | Единый корень, templates/ для ВМ и tests/ для проверок |
| scripts/, tests/, .github/workflows/ | Развёртывание, проверки и CI |
| docs/ | Инструкции оператора и демонстрация |

Полный список файлов текущей версии выводит `git ls-files`.

Для Yandex Cloud откройте [пошаговое развёртывание](docs/infrastructure.md). Один [корневой модуль](terraform/) управляет сетью, IAM, Lockbox, Cloud Registry, Object Storage, Managed PostgreSQL, очередями, функцией, группой ВМ и ALB. Для локального запуска Terraform не требуется.

```mermaid
flowchart TD
  Browser[Браузер] -->|HTTP| ALB[Application Load Balancer]
  Browser -->|HTTPS| Assets[Публичный бакет статики]
  ALB -->|8080| IG[Две приватные ВМ с Flask и worker]
  IG -->|TLS 6432| DB[(PostgreSQL и outbox)]
  IG --> NAT[NAT Gateway]
  NAT --> Secrets[Lockbox и Cloud Registry]
  NAT --> Queue[Message Queue]
  Queue -->|Триггер| Writer[Cloud Function]
  Queue -->|После повторных ошибок| DLQ[Очередь недоставленных сообщений]
  Writer -->|Запись JSON| History[Приватный бакет истории]
  NAT -->|Чтение JSON| History
```

Python 3.12, Flask 3.1.3, Gunicorn 23.0.0, SQLAlchemy 2.0.45, Psycopg 3.2.13, Alembic 1.17.2, PostgreSQL 16. Нужны Python 3.12, Docker с Compose v2 с поддержкой --wait и доступ к Docker Hub и PyPI. Команды выполняются в каталоге с docker-compose.yml.

## Запуск

В PowerShell вместо python3 можно использовать py -3.12. Для curl в Windows используйте curl.exe.

```bash
python3 scripts/init_env.py
docker compose up -d --build --wait
curl -fsS http://127.0.0.1:8080/health
docker compose exec -T api python -m unittest discover -s tests -v
```

Ожидается {"status":"ok"} и OK в конце тестов. Без Docker и установки пакетов доступны только проверки правил ввода.

```bash
python3 -m unittest discover -s tests -p test_domain.py -v
```

Скрипт один раз создаёт случайный пароль в .env. Сохраните его при перезапуске с прежним томом. PostgreSQL доступен внутри Compose, API слушает только локальный интерфейс хоста. Миграция выполняется перед запуском Gunicorn.

## Проверка интерфейса

1. Откройте http://127.0.0.1:8080/ и нажмите «Новая задача». Добавьте название, описание и вчерашнюю дату. Срок выделится красным по локальному времени браузера.
2. Перезагрузите страницу. Задача должна остаться в списке. Нажмите «Изменить», поменяйте только описание и проверьте, что название и срок сохранились.
3. Переключите статус на «Выполнена». Подсветка просрочки исчезнет. Нажмите «Выполнены» и найдите задачу по части названия. Счётчики показывают общую статистику независимо от поиска. На странице помещается 10 задач.
4. Нажмите корзину, сначала отмените удаление, затем подтвердите. Проверьте отсутствие записи после перезагрузки и в GET /api/tasks.

Для проверки интерфейса без Docker запустите `python3 tests/browser_smoke.py` и откройте http://127.0.0.1:8722/ в современном браузере. Ожидаются два зелёных результата 390 px и 1280 px со словом pass. Последний шаг специально имитирует сбой API, поэтому в тестовых окнах остаётся сообщение failure. Тест использует временную копию страницы и тестовые ответы fetch без подключения к БД. Для остановки нажмите Ctrl+C.

Локально Flask раздаёт /static. Для внешней статики укажите в .env переменную STATIC_BASE_URL со значением HTTPS-адреса каталога объектов без завершающего слеша и повторите docker compose up -d. В этот каталог нужно загрузить только style.css (text/css), app.js (application/javascript), logo.svg (image/svg+xml). В Network проверьте адрес каждого ресурса и Content-Type. Запросы /api остаются на домене приложения.

## Проверка вручную в Bash

```bash
set -eu
api=http://127.0.0.1:8080/api/tasks
id=$(curl -fsS "$api" -H 'Content-Type: application/json' -d '{"title":"Проверить ALB","description":"Две ВМ"}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
curl -fsS "$api/$id"
curl -fsS -X PATCH "$api/$id" -H 'Content-Type: application/json' -d '{"status":"done"}'
curl -fsS "$api?status=done&page=1&per_page=10"
curl -i -X DELETE "$api/$id"
curl -i "$api/$id"
curl -fsS "$api"
```

Ожидаемые коды по порядку — 201, 200, 200, 200, 204, 404, 200. После PATCH меняются статус и updated_at. Удалённый id отсутствует в списке. Тест test_crud также проверяет три события в outbox_events. Запускайте его на локальной базе, тест оставляет события истории.

| Метод | Путь | Результат |
|---|---|---|
| GET | /health | Проверка чтения обеих таблиц |
| GET | /api/version | Версия и экземпляр |
| GET | /api/statistics | Общее число и количество по статусам |
| GET | /api/tasks | items, total, page, per_page |
| POST | /api/tasks | Новая задача и заголовок Location |
| GET, PATCH, DELETE | /api/tasks/{id} | Чтение, изменение, удаление |

Для списка доступны q (подстрока названия), status (new, in_progress, done), page (от 1), per_page (1–100). Для создания нужен title длиной 1–200 символов. Необязательны description до 5000 символов, status и due_date в формате ГГГГ-ММ-ДД или null. Ошибки валидации возвращают 422, неверный JSON — 400, неверный тип содержимого — 415. Для поиска запроса в JSON-логах используйте заголовок X-Request-ID.

## Диагностика и остановка

```bash
docker compose ps
docker compose logs --tail 80 api db
docker compose exec -T api alembic current
docker compose down
```

Ожидаемая ревизия — 001. Обычная остановка сохраняет том базы. Для полного удаления локальных данных используйте docker compose down -v только после проверки, что данные больше не нужны.

## Как проверить историю

После запуска Compose выполните на хосте следующие команды.

```bash
python3 scripts/check_history.py
curl -fsS 'http://127.0.0.1:8080/api/history?per_page=5'
docker compose logs --tail 30 worker
```

Скрипт создаёт отдельную задачу, меняет её статус, удаляет и ждёт три события. Ожидается PASS с UUID задачи. Кнопка «История» в строке открывает журнал этой задачи, верхняя кнопка показывает также удаления. Записи содержат прежние и новые значения. Доступ к API без авторизации, используйте только учебные данные. Удаление задачи сохраняет её содержимое в истории.

В локальном Compose сервис emulator запускает Moto 5.1.17 без открытых портов. Значения testing действуют только для эмулятора. При отсутствии локального бакета worker повторно отправляет события из PostgreSQL для восстановления данных после перезапуска Moto. В режиме эмуляции worker также вызывает обработчик и удаляет успешно обработанные сообщения. В облаке это делает [триггер Yandex Message Queue](https://yandex.cloud/ru/docs/functions/concepts/trigger/ymq-trigger).

Для проверки задержки остановите только локальный обработчик командой `docker compose stop worker`. Измените задачу и откройте историю. Появится счётчик ожидающих записей. После `docker compose start worker` обновите журнал. Должно отобразиться изменение. Временная недоступность хранилища возвращает HTTP 503.

## Устройство обработчика

1. Flask записывает задачу и событие в одной транзакции. Процесс `python worker.py` выбирает строку с помощью FOR UPDATE SKIP LOCKED, отправляет её в очередь и затем отмечает отправку. При сбое транзакция откатывается, пауза между попытками растёт до 30 секунд.
2. Функция читает messages[].details.message.body и сохраняет JSON в приватный бакет по ключу `events/{task_id}/{event_id}.json`. Повторная доставка перезаписывает этот ключ теми же данными. При сбое функция выбрасывает исключение для повторной доставки.
3. GET /api/history и GET /api/tasks/{id}/history получают идентификаторы из БД и читают содержимое из S3. Параметры page и per_page задают страницу и размер до 10 событий. В total входят все события выборки, pending считает отсутствующие объекты текущей страницы. Порядок задаётся временем события, затем UUID.

Без внешних пакетов можно запустить тесты контракта и собрать архив функции.

```bash
python3 -m unittest discover -s tests -p test_history.py -v
python3 scripts/package_function.py
python3 -m zipfile -l history-writer.zip
```

В корне ZIP находятся index.py и requirements.txt. Точка входа — index.handler, зависимость — boto3 1.35.99. Для облака не задавайте TASKFLOW_EMULATOR. Передайте API и функции HISTORY_BUCKET, процессу отправки QUEUE_URL, API и отправителю DATABASE_URL. Для каждого процесса нужны соответствующие права и отдельные AWS_ACCESS_KEY_ID и AWS_SECRET_ACCESS_KEY из Lockbox. Не сохраняйте реальные ключи в Compose, Git или образах. Регион ru-central1, адреса [YMQ](https://yandex.cloud/ru/docs/message-queue/instruments/) и [Object Storage](https://yandex.cloud/ru/docs/storage/tools/boto) заданы в history_writer/index.py.

## Мониторинг и проверка оповещений

При полном развёртывании Terraform создаёт дашборд из 16 графиков, проверку /health через ALB каждую минуту и сбор показателей памяти и диска с ВМ. [Инструкция по Monium](docs/monitoring.md) описывает ручное подключение email, семь правил, изолированный тест 503 и проверку восстановления. Для реального уведомления необходимы работающий стенд и настроенный канал.

В проекте нет аутентификации пользователей, поэтому даже в приватном бакете храните только учебные данные. API истории доступен через публичный HTTP.
