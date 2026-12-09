[English](README.md) | [Русский](README_RU.md)

# Xray / Caddy Toolkit

Примеры конфигураций и инструменты обслуживания Linux на основе действующей инфраструктуры 3x-ui. Требуют адаптации; это не автоматический установщик.

## Шаблоны

| Фрагмент inbound Xray | Пример Caddy | Транспорт |
|---|---|---|
| CDN-GET.json | yandex-cdn.Caddyfile, vk-cdn.Caddyfile | XHTTP, исходящие данные через GET |
| CDN-POST.json | turboflare-cdn.Caddyfile | XHTTP, исходящие данные через POST |
| direct-xray-behind-caddy.json | direct.Caddyfile | XHTTP, TLS на Caddy |
| grpc-reality.json | Не требуется | gRPC / REALITY |

JSON — фрагменты inbound из панели, а не полные конфигурации Xray. Добавьте клиентов, сгенерируйте ключи в панели, замените демонстрационные домены и адреса, согласуйте параметры транспорта клиента. Некоторые поля требуют совместимых современных сборок Xray/UwURay. Возможности CDN и требования к TLS источника уточняйте у провайдера. Внутренние сертификаты Caddy требуют явного доверия со стороны клиента источника. Для REALITY нужны подходящая цель и назначенный локальный адрес; нельзя занимать тот же IP и порт, что и Caddy.

Caddy перезаписывает X-Real-IP и X-Forwarded-For адресом непосредственного соединения. За CDN это обычно адрес CDN, а не конечного пользователя. Не доверяйте произвольным заголовкам клиента. Оставляйте XHTTP на loopback и проверяйте правила доступа к источнику.

## Обновление UwURay

Linux x86-64, systemd, стандартный путь бинарника 3x-ui. Требуются Bash, curl, Python 3, util-linux, procps и GNU coreutils. Проверяются метаданные релиза GitHub, размер и SHA-256 файла; параллельные запуски блокируются, бинарник заменяется с попыткой отката при неудачной проверке процесса. Хеш не является независимой подписью, а проверка процесса не гарантирует подключение клиентов.

```sh
sudo install -m 0700 files/scripts/update-uwuray.sh /usr/local/bin/
sudo /usr/local/bin/update-uwuray.sh --check
sudo /usr/local/bin/update-uwuray.sh --apply
```

Для нескольких нод скопируйте `inventory/hosts.example.yml` в `inventory/hosts.yml`, заполните адреса и выполните:

```sh
ansible-playbook -i inventory/hosts.yml playbooks/deploy-uwuray.yml
```

Требуются Ansible и работающий cron на каждой ноде. Плейбук устанавливает скрипт и задачу root на 05:15 по времени сервера. Параметры `uwuray_update_hour` и `uwuray_update_minute` задаются отдельно для каждой ноды. Обновление перезапускает x-ui; сначала проверьте на одной ноде. Автообновление может установить несовместимый релиз.

## Обновление кастомного Caddy

Для Debian/Ubuntu с systemd, Go, xcaddy, git, curl, Python 3, dpkg и утилитами libcap. Предполагается, что `/usr/bin/caddy` указывает на `/usr/bin/caddy.custom`. Скрипт собирает Caddy с закреплёнными версиями модулей Naive forward proxy и rate-limit, валидирует конфигурацию и проверяет локальный HTTPS-сайт. Установите пример окружения в `/etc/caddy/build.env` с владельцем root и правами 0600, задайте HEALTH_HOST и проверьте версии. Файл исполняется как shell-код; не используйте недоверенные файлы.

```sh
sudo install -m 0700 files/scripts/update-caddy.sh /usr/local/bin/
sudo /usr/local/bin/update-caddy.sh --check
sudo /usr/local/bin/update-caddy.sh --apply
sudo /usr/local/bin/update-caddy.sh --rollback
```

## Проверка и лицензия

Публичные примеры обезличены, проверены разбор JSON/YAML и синтаксис Bash. Публичные варианты не развёртывались и не проходили сквозное тестирование. Перед применением проверьте их на установленных версиях Xray и Caddy. При подготовке публичных примеров использовался ИИ. Собственные файлы проекта — GPL-3.0-only; стороннее ПО сохраняет свои лицензии.
