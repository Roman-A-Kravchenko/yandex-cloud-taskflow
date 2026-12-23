# TaskFlow · часть 2 · интерфейс и REST API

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

## Границы второй части

Это локальное приложение без авторизации. Не публикуйте его в интернете. События записываются атомарно с задачами и пока остаются в PostgreSQL. Обработчик очереди, Cloud Function, облачная история, Terraform и мониторинг относятся к следующим частям.
