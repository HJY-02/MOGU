param([switch]$Portable, [switch]$Background)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
Set-Location $projectRoot
if (!(Test-Path .env)) {
 $dbSecret = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(24))
 $jwtSecret = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(48))
 @("DB_PASSWORD=$dbSecret", "JWT_SECRET=$jwtSecret") | Set-Content .env
}
foreach ($line in Get-Content .env) {
 if ($line -match '^([A-Z_]+)=(.*)$') { [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process') }
}
if ($Portable) {
 $pg = Join-Path $projectRoot '.tools\postgres\pgsql\bin'
 $data = Join-Path $projectRoot '.local\pgdata'
 New-Item -ItemType Directory -Force (Join-Path $projectRoot '.local') | Out-Null
 if (!(Test-Path (Join-Path $data 'PG_VERSION'))) {
  $passwordFile = Join-Path $projectRoot '.local\pg-password'
  $env:DB_PASSWORD | Set-Content -LiteralPath $passwordFile -NoNewline
  & "$pg\initdb.exe" -D $data -U mogu -A scram-sha-256 --encoding=UTF8 --locale=C "--pwfile=$passwordFile"
  if ($LASTEXITCODE -ne 0) { throw 'Database initialization failed.' }
  Remove-Item -LiteralPath $passwordFile
 }
 & "$pg\pg_ctl.exe" -D $data status | Out-Null
 if ($LASTEXITCODE -ne 0) {
  & "$pg\pg_ctl.exe" -D $data -l "$projectRoot\.local\postgres.log" -o '-p 54329 -h 127.0.0.1' start -w
  if ($LASTEXITCODE -ne 0) { throw 'Database startup failed.' }
 }
 $env:PGPASSWORD=$env:DB_PASSWORD
 $exists = & "$pg\psql.exe" -h 127.0.0.1 -p 54329 -U mogu -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='mogu'"
 if ($exists -ne '1') { & "$pg\createdb.exe" -h 127.0.0.1 -p 54329 -U mogu mogu }
 Remove-Item Env:\PGPASSWORD
} else {
 docker compose up -d --wait
 if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL could not start. Start Docker Desktop or use -Portable.' }
}
Set-Location backend
if ($Background) {
 & .\mvnw.cmd "-Dmaven.repo.local=$projectRoot\.tools\m2" -DskipTests package -q
 if ($LASTEXITCODE -ne 0) { throw 'Backend build failed.' }
 New-Item -ItemType Directory -Force "$projectRoot\.local" | Out-Null
 $process = Start-Process java -ArgumentList '-jar target/backend-0.0.1-SNAPSHOT.jar' -WorkingDirectory "$projectRoot\backend" -RedirectStandardOutput "$projectRoot\.local\server.log" -RedirectStandardError "$projectRoot\.local\server-error.log" -WindowStyle Hidden -PassThru
 $process.Id | Set-Content "$projectRoot\.local\server.pid"
 Write-Output "Server starting at http://127.0.0.1:8080 (PID $($process.Id))"
} else {
 & .\mvnw.cmd "-Dmaven.repo.local=$projectRoot\.tools\m2" spring-boot:run
}
