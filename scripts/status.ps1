param(
    [string]$BackendUrl = "http://127.0.0.1:8000",
    [int]$FrontendPort = 5173
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot

function Read-DotEnv {
    $values = @{}
    $envPath = Join-Path $ProjectRoot ".env"
    if (Test-Path -LiteralPath $envPath) {
        foreach ($line in Get-Content -LiteralPath $envPath) {
            if ($line -match "^\s*#" -or $line -notmatch "=") {
                continue
            }
            $parts = $line -split "=", 2
            $values[$parts[0].Trim()] = $parts[1].Trim()
        }
    }
    return $values
}

$envValues = Read-DotEnv
$token = $envValues["ARVUNO_API_TOKEN"]
$headers = @{}
if (-not [string]::IsNullOrWhiteSpace($token)) {
    $headers["Authorization"] = "Bearer $token"
} else {
    Write-Warning "ARVUNO_API_TOKEN is empty; API calls may return 401."
}

try {
    $health = Invoke-RestMethod -Uri "$BackendUrl/health" -TimeoutSec 5
} catch {
    Write-Host "Backend: FAIL - $($_.Exception.Message)"
    exit 1
}

Write-Host "Backend: OK - version $($health.version), environment $($health.environment)"

try {
    $status = Invoke-RestMethod -Uri "$BackendUrl/api/system/status" -Headers $headers -TimeoutSec 20
    $runtime = $status.data
} catch {
    Write-Host "System status: FAIL - $($_.Exception.Message)"
    exit 1
}

Write-Host "Database: $($runtime.database)"
Write-Host "Devices: $($runtime.online_device_count)/$($runtime.device_count) online"
Write-Host "Active tasks: $($runtime.active_task_count)"
Write-Host ""
Write-Host "Adapters:"
foreach ($adapter in $runtime.adapters) {
    Write-Host ("  {0,-18} {1,-12} {2}" -f $adapter.adapter_id, $adapter.status, $adapter.detail)
}

$haHealthy = $false
$haEntityCount = 0
try {
    $settings = Invoke-RestMethod -Uri "$BackendUrl/api/settings" -Headers $headers -TimeoutSec 10
    $haEntityCount = $settings.data.runtime.home_assistant_entity_limit
    $haHealthy = ($runtime.adapters | Where-Object { $_.adapter_id -eq "home_assistant" }).status -eq "healthy"
} catch {
    Write-Warning "Could not read runtime settings: $($_.Exception.Message)"
}

$frontendListening = $null -ne (
    Get-NetTCPConnection -State Listen -LocalPort $FrontendPort -ErrorAction SilentlyContinue |
        Select-Object -First 1
)
Write-Host ""
Write-Host "Frontend port ${FrontendPort}: $(if ($frontendListening) { 'listening' } else { 'not listening' })"
Write-Host "Home Assistant allowlist: $haEntityCount entit(ies)"
if ($haHealthy -and $haEntityCount -gt 0) {
    Write-Host "Hardware path: READY - Home Assistant is reachable and entities are allowlisted."
} elseif ($haEntityCount -eq 0) {
    Write-Host "Hardware path: NOT READY - no Home Assistant entities are allowlisted."
} else {
    Write-Host "Hardware path: WAITING - Home Assistant is not healthy yet."
}
