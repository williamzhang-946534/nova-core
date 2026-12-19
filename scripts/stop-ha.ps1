$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Docker = "D:\Program Files\Docker\Docker\resources\bin\docker.exe"
$ComposeDir = Join-Path $ProjectRoot "deploy\home-assistant"

if (-not (Test-Path -LiteralPath $Docker)) {
    throw "Docker CLI not found at $Docker."
}

$env:PATH = "D:\Program Files\Docker\Docker\resources\bin;$env:PATH"

try {
    & $Docker version --format "{{.Server.Version}}" 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Docker engine is not running; nothing to stop."
        exit 0
    }
} catch {
    Write-Host "Docker engine is not running; nothing to stop."
    exit 0
}

Push-Location $ComposeDir
try {
    & $Docker compose stop
    if ($LASTEXITCODE -ne 0) {
        throw "docker compose stop failed."
    }
} finally {
    Pop-Location
}

Write-Host "Home Assistant container stopped. Docker Desktop is still running."
