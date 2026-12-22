# Копия и восстановление

Из корня проекта в Windows:

```powershell
.\Запустить.cmd demo
.\Запустить.cmd backup
```

Первая команда поднимает локальную базу. Вторая создаёт логическую копию в формате PostgreSQL custom и печатает её путь. По умолчанию файлы лежат в `%LOCALAPPDATA%\IowaDB-2024\backups`. В копию входят таблицы, данные, определения представлений, функции, триггеры и привилегии. Формат архива сам по себе не шифрует содержимое. Копии с журналом правок следует хранить в каталоге с ограниченными правами.

## Проверка в отдельной базе

Команды ниже предназначены для PowerShell и кластера, который создал запускатель. В текущем кластере уже существуют четыре групповые роли проекта. Создаётся новая база с уникальным именем. Рабочая `iowa_lab` остаётся доступной.

```powershell
$cacheIowa = Join-Path $env:LOCALAPPDATA 'IowaDB-2024'
if ($env:IOWA_WORKDIR) { $cacheIowa = $env:IOWA_WORKDIR }
$binIowa = (Get-Content (Join-Path $cacheIowa 'pg-bin.txt') -Raw -Encoding UTF8).Trim()
$env:PGHOST = '127.0.0.1'
$env:PGPORT = '55424'
$env:PGUSER = 'iowa_owner'
$env:PGPASSWORD = (Get-Content (Join-Path $cacheIowa 'owner-password.txt') -Raw).Trim()
$env:PGCLIENTENCODING = 'UTF8'
$env:PYTHONUTF8 = '1'
$env:IOWA_DSN = $null
$restoreDb = 'iowa_verify_' + (Get-Date -Format 'yyyyMMddHHmmss')
$dumpIowa = Get-ChildItem (Join-Path $cacheIowa 'backups') -Filter '*.dump' |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
& "$binIowa/createdb.exe" $restoreDb
if ($LASTEXITCODE -ne 0) { throw 'Не удалось создать новую БД' }
& "$binIowa/pg_restore.exe" --exit-on-error --single-transaction -d $restoreDb $dumpIowa.FullName
if ($LASTEXITCODE -ne 0) { throw 'Ошибка восстановления' }
$env:PGDATABASE = $restoreDb
& "$cacheIowa/venv/Scripts/python.exe" python/main.py check
```

При переносе на новый кластер сначала создают роль владельца и групповые роли `iowa_analyst`, `iowa_operator`, `iowa_auditor`, `iowa_admin`. Они существуют на уровне кластера и не входят в дамп одной базы. Для расширений нужны `pg_stat_statements` и `pg_buffercache` из поставки PostgreSQL 17+. При переносе только исходного проекта достаточно обычной команды установки из README.

В контрольном восстановлении повторились все 2 590 975 позиций, 23 215 месячных итогов, восемь аналитических запросов и десять проверок прав. Отчёт проверки исходной и восстановленной базы совпал. [Протокол](../results/restore.json)
