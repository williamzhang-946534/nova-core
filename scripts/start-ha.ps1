param(
    [switch]$OpenBrowser
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$DockerDesktop = "D:\Program Files\Docker\Docker\Docker Desktop.exe"
$Docker = "D:\Program Files\Docker\Docker\resources\bin\docker.exe"
$ComposeDir = Join-Path $ProjectRoot "deploy\home-assistant"

if (-not (Test-Path -LiteralPath $Docker)) {
    throw "Docker CLI not found at $Docker. Install Docker Desktop or update the path in this script."
}

$env:PATH = "D:\Program Files\Docker\Docker\resources\bin;$env:PATH"

function Test-DockerEngine {
    try {
        $version = & $Docker version --format "{{.Server.Version}}" 2>$null
        return $LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($version)
    } catch {
        return $false
    }
}

if (-not (Test-DockerEngine)) {
    if (-not (Test-Path -LiteralPath $DockerDesktop)) {
        throw "Docker Desktop not found at $DockerDesktop."
    }
    Write-Host "Starting Docker Desktop..."
    Start-Process -FilePath $DockerDesktop -WindowStyle Hidden
    $deadline = (Get-Date).AddMinutes(4)
    while (-not (Test-DockerEngine)) {
        if ((Get-Date) -gt $deadline) {
            throw "Docker engine did not become ready within 4 minutes."
        }
        Start-Sleep -Seconds 3
    }
}

Write-Host "Docker engine is ready."
Push-Location $ComposeDir
try {
    & $Docker compose up -d
    if ($LASTEXITCODE -ne 0) {
        throw "docker compose up failed."
    }
} finally {
    Pop-Location
}

$deadline = (Get-Date).AddMinutes(4)
$ready = $false
do {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8123/" -UseBasicParsing -TimeoutSec 5
        if ($response.StatusCode -eq 200) {
            $ready = $true
            break
        }
    } catch {
        Start-Sleep -Seconds 3
    }
} while ((Get-Date) -lt $deadline)

if (-not $ready) {
    throw "Home Assistant did not become ready. Check: docker logs homeassistant"
}

Write-Host ""
Write-Host "Home Assistant is running."
Write-Host "  URL: http://127.0.0.1:8123/"
Write-Host "  First run: complete onboarding in the browser."
Write-Host "  Then: create a long-lived token in Profile -> Security."
Write-Host "  Put the token in .env as ARVUNO_HOME_ASSISTANT_TOKEN."
Write-Host "  Start Arvuno with: .\scripts\start-all.ps1"

if ($OpenBrowser) {
    Start-Process "http://127.0.0.1:8123/"
}
