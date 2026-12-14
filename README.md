# NomadStay

Мобильное приложение для поиска жилья для удалённой работы. Цель проекта и состав первой демоверсии описаны в [VISION.md](VISION.md)

В этой ветке есть Go API каталога, схема PostgreSQL и демонстрационные объекты в Хошимине. У объектов в тестовых данных стоит `is_demo: true`

## Локальный запуск

Понадобятся Go 1.23 или новее и запущенный Docker с Compose. Из корня проекта поднимите PostgreSQL 16, примените схему и загрузите демоданные

```powershell
docker compose up -d --wait db
docker compose exec -T db psql -U nomadstay -d nomadstay -v ON_ERROR_STOP=1 -f /sql/001_catalog.sql -f /sql/seed.sql
cd backend
go run ./cmd/server
```

SQL-файлы можно применить повторно с сохранением данных. База хранится в томе Docker. Остановить её можно командой `docker compose down` из корня проекта

Сервер по умолчанию слушает `http://127.0.0.1:8080`. Для другой базы задайте `DATABASE_URL`, для другого адреса сервера - `HTTP_ADDR`. Пароль `nomadstay` относится к локальному окружению из Compose

## Устройство бэкенда

- `backend/cmd/server` - читает конфигурацию, подключает PostgreSQL, собирает и запускает приложение
- `backend/internal/httpapi` - маршруты, HTTP-запросы и JSON-ответы
- `backend/internal/service` - сценарии поиска и проверки входных данных
- `backend/internal/domain` - модели, расчёт цены и правила дат проживания
- `backend/internal/postgres` - запросы к каталогу и проверка доступности номеров. Миграции лежат в `backend/sql`

HTTP-обработчики вызывают сервисы. Сервисы описывают, какие операции им нужны от базы, а пакет `postgres` реализует эти операции

## Проверка каталога

В отдельном окне PowerShell

```powershell
Invoke-RestMethod http://127.0.0.1:8080/health

$search = @{
    city = 'Ho Chi Minh City'
    check_in = '2027-01-15'
    check_out = '2027-01-25'
    guests = 2
    filters = @{max_total_price = 625; min_wifi_mbps = 50; has_verified_workspace = $true}
}
$results = Invoke-RestMethod -Method Post `
    -Uri http://127.0.0.1:8080/api/v1/properties/search `
    -ContentType 'application/json' -Body ($search | ConvertTo-Json)
$results.items

$propertyId = $results.items[0].property_id
Invoke-RestMethod "http://127.0.0.1:8080/api/v1/properties/${propertyId}?check_in=2027-01-15&check_out=2027-01-25&guests=2"
```

Контрольный результат - Saigon Work Studio за 625 USD на 10 ночей. В стоимость входят 45 USD обязательных сборов, из которых 10 USD нужно заплатить на месте. Возвратный депозит 50 USD показан отдельно. Ночь выезда в срок проживания не входит

Демоданные покрывают ночи с 1 января по 28 февраля 2027 года. Если объект есть, а подходящих номеров на выбранные даты нет, карточка возвращает пустой список `rooms`. При фильтре по Wi-Fi объект без замера не попадает в выдачу

## Тесты

Из папки `backend`

```powershell
go test ./...
go vet ./...
```

Интеграционные тесты используют отдельные схемы PostgreSQL, в которые сами загружают структуру и демоданные. У пользователя базы должно быть право создавать схемы

```powershell
$env:NOMADSTAY_TEST_DATABASE_URL = 'postgres://nomadstay:nomadstay@127.0.0.1:5432/nomadstay?sslmode=disable'
go test -count=1 -run 'TestCatalogWithPostgres' ./...
```
