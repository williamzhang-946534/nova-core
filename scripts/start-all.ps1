param(
    [switch]$Lan,
    [switch]$NoFrontend,
    [switch]$NoBackend,
    [switch]$OpenFirewall,
    [string]$PythonPath = "",
    [string]$PackageManagerPath = "",
    [int]$BackendPort = 8000,
    [int]$FrontendPort = 5173
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$RunDir = Join-Path $ProjectRoot "tmp\run"
New-Item -ItemType Directory -Force -Path $RunDir | Out-Null

function Get-LanIpAddress {
    $routes = Get-NetRoute `
        -AddressFamily IPv4 `
        -DestinationPrefix "0.0.0.0/0" `
        -ErrorAction SilentlyContinue |
        Sort-Object RouteMetric, InterfaceMetric
    foreach ($route in $routes) {
        $address = Get-NetIPAddress `
            -AddressFamily IPv4 `
            -InterfaceIndex $route.InterfaceIndex `
            -ErrorAction SilentlyContinue |
            Where-Object {
                $_.IPAddress -notlike "127.*" -and
                $_.IPAddress -notlike "169.254.*"
            } |
            Select-Object -First 1
        if ($null -ne $address) {
            return $address.IPAddress
        }
    }
    return $null
}

function Test-PortListening {
    param([int]$Port)
    return $null -ne (
        Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue |
            Select-Object -First 1
    )
}

function Wait-HttpReady {
    param(
        [string]$Url,
        [int]$TimeoutSeconds = 90
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        try {
            $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 3
            if ($response.StatusCode -ge 200 -and $response.StatusCode -lt 500) {
                return $true
            }
        } catch {
            Start-Sleep -Seconds 1
        }
    } while ((Get-Date) -lt $deadline)
    return $false
}

$lanIp = Get-LanIpAddress

if ($Lan) {
    $env:ARVUNO_HOST = "0.0.0.0"
    $env:ARVUNO_PORT = "$BackendPort"
    $env:VITE_DEV_HOST = "0.0.0.0"

    $origins = @(
        "http://127.0.0.1:$FrontendPort",
        "http://localhost:$FrontendPort"
    )
    if (-not [string]::IsNullOrWhiteSpace($lanIp)) {
        $origins += "http://${lanIp}:$FrontendPort"
    }
    $env:ARVUNO_CORS_ORIGINS = $origins | ConvertTo-Json -Compress
}

$started = @{}

if (-not $NoBackend) {
    if (Test-PortListening -Port $BackendPort) {
        try {
            $existingHealth = Invoke-RestMethod -Uri "http://127.0.0.1:$BackendPort/health" -TimeoutSec 3
            if ($existingHealth.status -ne "ok") {
                throw "Unexpected health response."
            }
        } catch {
            throw "Backend port $BackendPort is in use by another service."
        }
        Write-Host "Backend port $BackendPort is already listening; skipping backend start."
        if ($Lan) {
            Write-Warning "Backend was already running. Run .\scripts\stop-all.ps1 first to apply LAN mode."
        }
    } else {
        $backendScript = Join-Path $PSScriptRoot "start-backend.ps1"
        $backendOut = Join-Path $RunDir "backend.out.log"
        $backendErr = Join-Path $RunDir "backend.err.log"
        $backendArgs = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", $backendScript
        )
        if (-not [string]::IsNullOrWhiteSpace($PythonPath)) {
            $backendArgs += @("-PythonPath", $PythonPath)
        }
        $backendProcess = Start-Process `
            -FilePath "powershell" `
            -ArgumentList $backendArgs `
            -WorkingDirectory $ProjectRoot `
            -WindowStyle Hidden `
            -RedirectStandardOutput $backendOut `
            -RedirectStandardError $backendErr `
            -PassThru
        Set-Content -LiteralPath (Join-Path $RunDir "backend.pid") -Value $backendProcess.Id
        $started["backend"] = $backendProcess.Id
        Write-Host "Starting backend (PID $($backendProcess.Id))..."
    }
}

if (-not $NoFrontend) {
    if (Test-PortListening -Port $FrontendPort) {
        Write-Host "Frontend port $FrontendPort is already listening; skipping frontend start."
        if ($Lan) {
            Write-Warning "Frontend was already running. Run .\scripts\stop-all.ps1 first to apply LAN mode."
        }
    } else {
        $frontendScript = Join-Path $PSScriptRoot "start-frontend.ps1"
        $frontendOut = Join-Path $RunDir "frontend.out.log"
        $frontendErr = Join-Path $RunDir "frontend.err.log"
        $frontendArgs = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", $frontendScript
        )
        if (-not [string]::IsNullOrWhiteSpace($PackageManagerPath)) {
            $frontendArgs += @("-PackageManagerPath", $PackageManagerPath)
        }
        $frontendProcess = Start-Process `
            -FilePath "powershell" `
            -ArgumentList $frontendArgs `
            -WorkingDirectory $ProjectRoot `
            -WindowStyle Hidden `
            -RedirectStandardOutput $frontendOut `
            -RedirectStandardError $frontendErr `
            -PassThru
        Set-Content -LiteralPath (Join-Path $RunDir "frontend.pid") -Value $frontendProcess.Id
        $started["frontend"] = $frontendProcess.Id
        Write-Host "Starting frontend (PID $($frontendProcess.Id))..."
    }
}

if ($started.ContainsKey("backend")) {
    if (-not (Wait-HttpReady -Url "http://127.0.0.1:$BackendPort/health" -TimeoutSeconds 120)) {
        Write-Host "Backend did not become ready. Recent log:"
        Get-Content -LiteralPath (Join-Path $RunDir "backend.err.log") -Tail 40 -ErrorAction SilentlyContinue
        Get-Content -LiteralPath (Join-Path $RunDir "backend.out.log") -Tail 40 -ErrorAction SilentlyContinue
        throw "Backend startup failed."
    }
}

if ($started.ContainsKey("frontend")) {
    if (-not (Wait-HttpReady -Url "http://127.0.0.1:$FrontendPort" -TimeoutSeconds 120)) {
        Write-Host "Frontend did not become ready. Recent log:"
        Get-Content -LiteralPath (Join-Path $RunDir "frontend.err.log") -Tail 40 -ErrorAction SilentlyContinue
        Get-Content -LiteralPath (Join-Path $RunDir "frontend.out.log") -Tail 40 -ErrorAction SilentlyContinue
        throw "Frontend startup failed."
    }
}

Write-Host ""
Write-Host "Arvuno is running."
Write-Host "  Backend:  http://127.0.0.1:$BackendPort"
Write-Host "  API docs: http://127.0.0.1:$BackendPort/docs"
Write-Host "  Frontend: http://127.0.0.1:$FrontendPort"
if ($Lan -and -not [string]::IsNullOrWhiteSpace($lanIp)) {
    Write-Host "  LAN:      http://${lanIp}:$FrontendPort"
}
Write-Host "  Logs:     $RunDir"
Write-Host "  Stop:     .\scripts\stop-all.ps1"

if ($Lan) {
    if ($OpenFirewall) {
        $isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator
        )
        if (-not $isAdmin) {
            Write-Warning "OpenFirewall requires an elevated PowerShell session."
        } else {
            New-NetFirewallRule `
                -DisplayName "Arvuno Core LAN" `
                -Direction Inbound `
                -Protocol TCP `
                -LocalPort $BackendPort, $FrontendPort `
                -Action Allow `
                -Profile Private `
                -ErrorAction SilentlyContinue | Out-Null
            Write-Host "  Firewall: allowed TCP $BackendPort and $FrontendPort on the Private profile."
        }
    } else {
        Write-Host "  Firewall: if the phone cannot connect, run this script again with -OpenFirewall"
        Write-Host "             from an elevated PowerShell session."
    }
}
