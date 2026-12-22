# Keep this script ASCII so that Windows PowerShell 5.1 can read it.
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$cache = Join-Path $env:LOCALAPPDATA 'IowaDB-2024'
if ($env:IOWA_WORKDIR) { $cache = $env:IOWA_WORKDIR }
New-Item -ItemType Directory -Force -Path $cache | Out-Null
# initdb on Windows passes bootstrap paths in the system code page.
$folders = New-Object -ComObject Scripting.FileSystemObject
$cache = $folders.GetFolder($cache).ShortPath
$cluster = Join-Path $cache 'server'
$binHint = Join-Path $cache 'pg-bin.txt'
$secretFile = Join-Path $cache 'owner-password.txt'
$venv = Join-Path $cache 'venv'
$python = Join-Path $venv 'Scripts/python.exe'

function Run([string]$exe, [string[]]$commandArgs) {
    & $exe @commandArgs
    if ($LASTEXITCODE -ne 0) { throw "$exe failed ($LASTEXITCODE)." }
}
$bin = $env:IOWA_PG_BIN
if (!$bin -and (Test-Path -LiteralPath $binHint)) { $bin = (Get-Content -LiteralPath $binHint -Encoding UTF8 -Raw).Trim() }
if (!$bin) {
    $bin = Get-ChildItem "$env:ProgramFiles/PostgreSQL/*/bin/pg_ctl.exe" -ErrorAction SilentlyContinue |
        Sort-Object { [int]$_.Directory.Parent.Name } -Descending | Select-Object -First 1 -ExpandProperty DirectoryName
}
if (!$bin) { throw 'Install PostgreSQL 17+ or set IOWA_PG_BIN to its bin directory. See README.md.' }
$bin = $folders.GetFolder($bin).ShortPath
$ctl = Join-Path $bin 'pg_ctl.exe'
if (!(Test-Path -LiteralPath $ctl)) { throw "pg_ctl.exe not found in $bin" }
[IO.File]::WriteAllText($binHint, $bin, [Text.UTF8Encoding]::new($false))
if ($args.Count -eq 1 -and $args[0] -eq 'stop') {
    if (Test-Path "$cluster/postmaster.pid") { Run $ctl @('-D',$cluster,'-m','fast','-w','stop') }
    exit 0
}

if (!(Test-Path "$cluster/PG_VERSION")) {
    if (!(Test-Path $secretFile)) {
        [IO.File]::WriteAllText($secretFile, [guid]::NewGuid().ToString('N'), [Text.Encoding]::ASCII)
    }
    Run (Join-Path $bin 'initdb.exe') @('-D',$cluster,'-U','iowa_owner','--encoding=UTF8','--locale=C','--auth=scram-sha-256',"--pwfile=$secretFile")
    @("listen_addresses = '127.0.0.1'", "port = 55424", "shared_preload_libraries = 'pg_stat_statements'") |
        Add-Content -LiteralPath "$cluster/postgresql.conf" -Encoding ASCII
}
if (!(Test-Path $secretFile)) { throw 'Local cluster password file missing. See README for the external-server option.' }
$env:PGPASSWORD = (Get-Content -LiteralPath $secretFile -Raw).Trim()
$env:PGHOST='127.0.0.1'
$env:PGPORT='55424'
$env:PGUSER='iowa_owner'
$env:PGCLIENTENCODING='UTF8'
$env:PGDATABASE='iowa_lab'
$env:IOWA_DSN=$null
$env:PYTHONUTF8='1'
$env:PYTHONIOENCODING='utf-8'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
& $ctl -D $cluster status *> $null
if ($LASTEXITCODE -ne 0) { Run $ctl @('-D',$cluster,'-l',"$cache/postgres.log",'-w','start') }
$psql = Join-Path $bin 'psql.exe'
$exists = & $psql -X -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname='iowa_lab'"
if ($LASTEXITCODE -ne 0) { throw 'Cannot connect to the local PostgreSQL cluster.' }
if (!$exists) { Run (Join-Path $bin 'createdb.exe') @('iowa_lab') }
if ($args.Count -eq 1 -and $args[0] -eq 'backup') {
    $backupDir = Join-Path $cache 'backups'
    New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
    $backup = Join-Path $backupDir ("iowa-" + (Get-Date -Format 'yyyyMMdd-HHmmssfff') + ".dump")
    Run (Join-Path $bin 'pg_dump.exe') @('-Fc','-f',$backup,'iowa_lab')
    Write-Output $backup
    exit 0
}

if (!(Test-Path $python)) { Run 'py' @('-3','-m','venv',$venv) }
$req = (Get-Content -LiteralPath 'requirements.txt' -Raw).Trim()
$marker = Join-Path $venv 'iowa-requirements.txt'
if (!(Test-Path $marker) -or (Get-Content $marker -Raw).Trim() -ne $req) {
    Run $python @('-m','pip','install','--disable-pip-version-check','-r','requirements.txt')
    Set-Content -Path $marker -Value $req -Encoding ASCII
}
if ($args.Count -eq 0) { $command = @('demo') } else { $command = $args }
Run $python (@('python/main.py') + $command)
