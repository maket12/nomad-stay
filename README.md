# NomadStay

Мобильное приложение для поиска жилья для удалённой работы. Цель проекта и состав первой демоверсии описаны в [VISION.md](VISION.md)

В репозитории есть Android-клиент на Flutter, Go API каталога и тестового бронирования, схема PostgreSQL и демонстрационные объекты в Хошимине. У объектов в тестовых данных стоит `is_demo: true`

## Локальный запуск

Понадобятся Go 1.23 или новее и запущенный Docker с Compose. Из корня проекта поднимите PostgreSQL 16, примените схему и загрузите демоданные

```powershell
docker compose up -d --wait db
docker compose exec -T db psql -U nomadstay -d nomadstay -v ON_ERROR_STOP=1 -f /sql/001_catalog.sql -f /sql/002_bookings.sql -f /sql/003_users.sql -f /sql/seed.sql
cd backend
$env:NOMADSTAY_DEMO_TOKEN_1 = 'local-demo-user-one'
$env:NOMADSTAY_DEMO_TOKEN_2 = 'local-demo-user-two'
go run ./cmd/server
```

SQL-файлы можно применить повторно с сохранением данных. Команда выше подходит и для обновления уже запущенной базы. Миграция `003_users.sql` добавляет таблицу учётных записей с email и хешем пароля. Email уникален без учёта регистра

База хранится в томе Docker. Остановить её можно командой `docker compose down` из корня проекта

Сервер по умолчанию слушает `http://127.0.0.1:8080`. Для другой базы задайте `DATABASE_URL`, для другого адреса сервера - `HTTP_ADDR`. Пароль `nomadstay` относится к локальному окружению из Compose

## Устройство бэкенда

- `backend/cmd/server` - читает конфигурацию, подключает PostgreSQL, собирает и запускает приложение
- `backend/internal/httpapi` - маршруты, проверка токенов, HTTP-запросы и JSON-ответы
- `backend/internal/service` - сценарии поиска и бронирования, проверка входных данных и правила выбора жилья
- `backend/internal/domain` - модели, расчёт цены и правила дат проживания
- `backend/internal/postgres` - запросы, транзакции и блокировки номеров. Миграции лежат в `backend/sql`

HTTP-обработчики вызывают сервисы. Сервисы описывают, какие операции им нужны от базы, а пакет `postgres` реализует эти операции

## Мобильное приложение

Понадобятся Flutter 3.50 и Android SDK. Запустите Go API по инструкции выше, откройте Android-эмулятор и выполните из папки `mobile`

```powershell
flutter pub get
flutter run
```

На эмуляторе клиент по умолчанию обращается к Go API по адресу `http://10.0.2.2:8080`. Для другого адреса передайте `--dart-define=API_BASE_URL=<адрес>`. Локальный HTTP доступен в отладочной сборке. [Сетевые адреса Android Emulator](https://developer.android.com/studio/run/emulator-networking-address)

В приложении доступен маршрут «поиск → выдача → карточка». Для контрольного поиска оставьте Хошимин, двух гостей и даты 15–25 января 2027 года, задайте бюджет 625 USD и Wi-Fi от 50 Мбит/с и включите фильтр рабочего места. В выдаче появится Saigon Work Studio. В карточке видны источник замера и разбивка стоимости по номерам

HTTP-клиент и модели находятся в `mobile/lib/catalog`, экраны - в `mobile/lib/catalog/ui`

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

### Сценарии показа каталога

Для всех примеров выберите Хошимин, 15–25 января 2027 года и двух гостей. Перед новым поиском очистите фильтры предыдущего

| Сценарий | Фильтры | Что показать |
| --- | --- | --- |
| Сравнить жильё | Бюджет до 1000 USD, Wi-Fi от 40 Мбит/с и подтверждённое рабочее место | Lotus Courtyard Rooms за 325 USD с 42 Мбит/с, Saigon Work Studio за 625 USD со 115 Мбит/с и Skyline Desk Suites за 940 USD со 180 Мбит/с |
| Пустая выдача | Wi-Fi от 200 Мбит/с | Подходящих вариантов нет. Уменьшите порог до 180 Мбит/с, чтобы найти Skyline Desk Suites |
| Карточка без замера | Бюджет до 450 USD и подтверждённое рабочее место. Порог Wi-Fi не задан | У Lantern House Coliving за 410 USD есть рабочая зона, а для Wi-Fi показано «Нет данных». Если задать Wi-Fi от 1 Мбит/с, объект исчезнет из выдачи |

Все объекты и замеры в этом наборе вымышлены. Каталог уже хранит карточки жилья, номера, доступность по датам и замеры Wi-Fi с датой и источником отдельно. В дальнейшем карточки, тарифы и доступность можно наполнять из анкет владельцев и разрешённых источников объявлений, а замеры принимать от гостей. Внешние источники можно подключать на стороне сервера, сохраняя текущие запросы приложения к каталогу

## Проверка бронирования

Для действий с бронью передайте `access_token`, полученный при входе, или один из двух демотокенов из настроек сервера. Открыть и оплатить бронь может только её владелец. При повторе запроса бронирования используйте тот же `Idempotency-Key` и те же данные. Для нового бронирования сгенерируйте новый ключ

```powershell
$owner = @{Authorization = 'Bearer local-demo-user-one'}
$headers = $owner.Clone()
$headers['Idempotency-Key'] = [guid]::NewGuid().ToString()
$request = @{
    room_id = '20000000-0000-4000-8000-000000000001'
    check_in = '2027-02-01'
    check_out = '2027-02-04'
    guests = 2
}
$booking = Invoke-RestMethod -Method Post `
    -Uri http://127.0.0.1:8080/api/v1/bookings `
    -Headers $headers -ContentType 'application/json' -Body ($request | ConvertTo-Json)
$bookingUrl = "http://127.0.0.1:8080/api/v1/bookings/$($booking.booking_id)"
Invoke-RestMethod -Uri $bookingUrl -Headers $owner
Invoke-RestMethod -Method Post -Uri "$bookingUrl/demo-payment" `
    -Headers $owner -ContentType 'application/json' -Body '{"outcome":"success"}'
```

До оплаты номер удерживается 15 минут. Успешная имитация оплаты подтверждает бронь, `failure` сразу освобождает номер. Повтор того же исхода возвращает текущий статус. Подтверждение после истечения резерва отклоняется

Поля и примеры запросов описаны в [OpenAPI](backend/openapi.yaml)

## Регистрация и вход

Перед запуском сервера примените миграцию `003_users.sql` и задайте `AUTH_JWT_SECRET`. Для локальной проверки можно сгенерировать ключ в PowerShell 7

```powershell
$env:AUTH_JWT_SECRET = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
go run ./cmd/server
```

Оба запроса принимают JSON с полями `email` и `password`. Для регистрации пароль должен содержать минимум 12 символов и занимать не больше 72 байт

- `POST /api/v1/auth/register` возвращает `201` с полями `id` и `email`. Повторный email возвращает `409`
- `POST /api/v1/auth/login` возвращает `200` с полями `access_token`, `token_type` и `expires_in`. Токен действует 3600 секунд. Неверный email или пароль возвращает `401`

Передайте токен учётной записи в `Authorization: Bearer <access_token>`, чтобы открыть свой профиль или брони

- `GET /api/v1/me` возвращает `id` и `email` текущего пользователя
- `GET /api/v1/me/bookings` возвращает свои брони в массиве `items`. Для каждой брони доступны даты, текущий статус, валюта и итоговая цена `pricing.final_total_price`. У нового пользователя `items` пуст

Чтобы проверить весь сценарий с учётной записью, зарегистрируйте двух пользователей и войдите под каждым. В примере бронирования выше замените демотокен в `$owner` на `access_token` первого пользователя. После тестовой оплаты `GET /api/v1/me/bookings` покажет подтверждённую бронь в его списке. С токеном второго пользователя запросы `GET $bookingUrl` и `POST $bookingUrl/demo-payment` вернут `404`. Его список броней не содержит эту запись

## Тесты

Из папки `backend`

```powershell
go test ./...
go vet ./...
```

Интеграционные тесты используют отдельные схемы PostgreSQL, в которые сами загружают структуру и демоданные. У пользователя базы должно быть право создавать схемы

```powershell
$env:NOMADSTAY_TEST_DATABASE_URL = 'postgres://nomadstay:nomadstay@127.0.0.1:5432/nomadstay?sslmode=disable'
go test -count=1 -run 'Test(Auth|Catalog|Bookings|Profile)WithPostgres' ./...
```

Из папки `mobile` команда `flutter test` выполняет тесты интерфейса и HTTP-клиента с подменой ответов. Чтобы отдельно проверить клиент на запущенном Go API с демоданными, выполните

```powershell
$env:NOMADSTAY_API_TEST_URL = 'http://127.0.0.1:8080'
flutter test test/catalog_live_test.dart
```
