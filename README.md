# NomadStay

NomadStay — Android-приложение для поиска и краткосрочного бронирования жилья для удалённой работы. В каталоге можно сравнить полную стоимость проживания, скорость Wi‑Fi и наличие рабочего места

## Возможности

- Поиск свободных номеров по датам и числу гостей, с фильтрами по бюджету, Wi‑Fi и рабочему месту
- Карточка жилья с разбивкой цены на оплату сейчас, платежи на месте и возвратный депозит. Для Wi‑Fi указаны дата и источник замера, если эти данные есть
- Вход по email, резерв номера на 15 минут, тестовая оплата и список своих броней

Каталог содержит демонстрационные объекты в Хошимине. Оплата тестовая, деньги не списываются

Клиент написан на Flutter, сервер — на Go. Данные хранятся в PostgreSQL 16

## Локальный запуск

Понадобятся Docker Desktop, Go 1.23 или новее и Android-эмулятор. Из корня репозитория в PowerShell 7:

```powershell
docker compose up -d --wait db
docker compose exec -T db psql -U nomadstay -d nomadstay -v ON_ERROR_STOP=1 -f /sql/001_catalog.sql -f /sql/002_bookings.sql -f /sql/003_users.sql -f /sql/seed.sql

cd backend
$env:AUTH_JWT_SECRET = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
go run ./cmd/server
```

Скачайте архив с APK из последней успешной сборки [Build Android APK](https://github.com/maket12/nomad-stay/actions/workflows/android-apk.yml), распакуйте его и установите `app-debug.apk` в эмулятор. Клиент подключается к локальному серверу через `http://10.0.2.2:8080`. Для запуска из исходников выполните `flutter pub get` и `flutter run` из папки `mobile`

Поиск доступен без аккаунта. Для бронирования создайте учётную запись в отдельном окне PowerShell и войдите в приложении с теми же данными

```powershell
Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:8080/api/v1/auth/register' `
  -ContentType 'application/json' `
  -Body (@{ email = 'demo@example.test'; password = 'NomadStay-demo-2027' } | ConvertTo-Json)
```

Для первого поиска подойдут Хошимин, два гостя и даты 15–25 января 2027 года

[Видение продукта](VISION.md) · [Документы проекта](docs/) · [Контракт API](backend/openapi.yaml)
