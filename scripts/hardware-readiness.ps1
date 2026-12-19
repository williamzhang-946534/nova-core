param(
    [string]$BackendUrl = "http://127.0.0.1:8000",
    [string]$HaBaseUrl = "",
    [string]$HaToken = "",
    [int]$MaxStateAgeMinutes = 5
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

function Write-Check {
    param(
        [string]$Id,
        [string]$State,
        [string]$Detail
    )
    $color = switch ($State) {
        "PASS" { "Green" }
        "FAIL" { "Red" }
        "MANUAL" { "Yellow" }
        default { "Gray" }
    }
    Write-Host ("  {0,-4} {1,-6} {2}" -f $Id, $State, $Detail) -ForegroundColor $color
}

function Get-AgeMinutes {
    param($Value)
    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
        return $null
    }
    if ($Value -is [datetime]) {
        $kind = if ($Value.Kind -eq [DateTimeKind]::Utc) { $Value } else {
            [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc)
        }
        return ([datetimeoffset]::UtcNow - [datetimeoffset]$kind).TotalMinutes
    }
    try {
        $parsed = [datetimeoffset]::Parse(
            [string]$Value,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeUniversal -bor
                [Globalization.DateTimeStyles]::AdjustToUniversal
        )
        return ([datetimeoffset]::UtcNow - $parsed).TotalMinutes
    } catch {
        return $null
    }
}

$envValues = Read-DotEnv
$apiToken = $envValues["ARVUNO_API_TOKEN"]
if ([string]::IsNullOrWhiteSpace($HaBaseUrl)) {
    $HaBaseUrl = $envValues["ARVUNO_HOME_ASSISTANT_URL"]
}
if ([string]::IsNullOrWhiteSpace($HaToken)) {
    $HaToken = $envValues["ARVUNO_HOME_ASSISTANT_TOKEN"]
}

$allowRaw = $envValues["ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS"]
$allowedEntities = @()
if (-not [string]::IsNullOrWhiteSpace($allowRaw)) {
    try {
        $allowedEntities = @($allowRaw | ConvertFrom-Json)
    } catch {
        $allowedEntities = @($allowRaw -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
}

$headers = @{}
if (-not [string]::IsNullOrWhiteSpace($apiToken)) {
    $headers["Authorization"] = "Bearer $apiToken"
}

Write-Host "Arvuno hardware readiness"
Write-Host "========================="
Write-Host ""

$backendOk = $false
try {
    $health = Invoke-RestMethod -Uri "$BackendUrl/health" -TimeoutSec 5
    $backendOk = $true
    Write-Check "B1" "PASS" "Backend is reachable (version $($health.version))."
} catch {
    Write-Check "B1" "FAIL" "Backend is unreachable: $($_.Exception.Message)"
}

$systemStatus = $null
if ($backendOk) {
    try {
        $systemStatus = (Invoke-RestMethod -Uri "$BackendUrl/api/system/status" -Headers $headers -TimeoutSec 20).data
        Write-Check "B2" "PASS" "Database: $($systemStatus.database); devices: $($systemStatus.online_device_count)/$($systemStatus.device_count) online."
    } catch {
        Write-Check "B2" "FAIL" "System status is unavailable: $($_.Exception.Message)"
    }
}

$haStates = @()
$haReachable = $false
if (-not [string]::IsNullOrWhiteSpace($HaBaseUrl) -and -not [string]::IsNullOrWhiteSpace($HaToken)) {
    $HaBaseUrl = $HaBaseUrl.TrimEnd("/")
    $haHeaders = @{ Authorization = "Bearer $HaToken" }
    try {
        Invoke-RestMethod -Uri "$HaBaseUrl/api/" -Headers $haHeaders -TimeoutSec 10 | Out-Null
        $haStates = @(Invoke-RestMethod -Uri "$HaBaseUrl/api/states" -Headers $haHeaders -TimeoutSec 15)
        $haReachable = $true
        Write-Check "H1" "PASS" "Home Assistant is reachable."
    } catch {
        Write-Check "H1" "FAIL" "Home Assistant is unreachable: $($_.Exception.Message)"
    }
} else {
    Write-Check "H1" "FAIL" "Home Assistant URL or token is not configured."
}

if ($allowedEntities.Count -eq 0) {
    Write-Check "H2" "FAIL" "No Home Assistant entity allowlist is configured."
} elseif (-not $haReachable) {
    Write-Check "H2" "FAIL" "Cannot verify the allowlist because Home Assistant is unreachable."
} else {
    $missing = @($allowedEntities | Where-Object {
        $haStates.entity_id -notcontains $_
    })
    if ($missing.Count -eq 0) {
        Write-Check "H2" "PASS" "All $($allowedEntities.Count) allowlisted entities exist in Home Assistant."
    } else {
        Write-Check "H2" "FAIL" "Missing entities: $($missing -join ', ')"
    }
}

$devices = @()
if ($backendOk) {
    try {
        $devices = @((Invoke-RestMethod -Uri "$BackendUrl/api/devices?page_size=100" -Headers $headers -TimeoutSec 20).data)
    } catch {
        Write-Check "H4" "FAIL" "Cannot read Arvuno devices: $($_.Exception.Message)"
    }
}

$deviceByExternalId = @{}
foreach ($device in $devices) {
    $deviceByExternalId[[string]$device.external_id] = $device
}

$projectionMissing = @()
$badStates = @()
$stateMissing = @()
$stateStale = @()
$sourceMissing = @()
$unitMissing = @()
$estimateMissing = @()

foreach ($entityId in $allowedEntities) {
    $haState = $haStates | Where-Object { $_.entity_id -eq $entityId } | Select-Object -First 1
    if ($null -ne $haState) {
        if ([string]$haState.state -in @("unknown", "unavailable", "none", "")) {
            $badStates += "$entityId ($($haState.state))"
        }
        $unit = [string]$haState.attributes.unit_of_measurement
        $unitRequired = [string]$haState.attributes.device_class -in @(
            "temperature",
            "humidity",
            "pressure",
            "carbon_dioxide",
            "pm25",
            "illuminance"
        )
        if ($unitRequired -and [string]::IsNullOrWhiteSpace($unit)) {
            $unitMissing += $entityId
        }
    }

    $device = $deviceByExternalId[$entityId]
    if ($null -eq $device) {
        $projectionMissing += $entityId
        continue
    }

    try {
        $detail = (Invoke-RestMethod -Uri "$BackendUrl/api/devices/$($device.id)" -Headers $headers -TimeoutSec 15).data
        $latest = $detail.latest_state
        if ($null -eq $latest -or [string]::IsNullOrWhiteSpace([string]$latest.observed_at)) {
            $stateMissing += $entityId
            continue
        }
        $age = Get-AgeMinutes $latest.observed_at
        if ($null -ne $age -and $age -gt $MaxStateAgeMinutes) {
            $stateStale += "$entityId ($([math]::Round($age, 1)) min)"
        }
        if ([string]::IsNullOrWhiteSpace([string]$device.entity_id)) {
            $sourceMissing += $entityId
        } else {
            $observations = @((Invoke-RestMethod `
                -Uri "$BackendUrl/api/observations?entity_id=$($device.entity_id)&page_size=10" `
                -Headers $headers -TimeoutSec 15).data)
            $withSource = @($observations | Where-Object {
                -not [string]::IsNullOrWhiteSpace([string]$_.observed_at_source) -and
                [string]$_.observed_at_source -ne "unknown"
            })
            if ($withSource.Count -eq 0) {
                $sourceMissing += $entityId
            }
        }

        $estimates = @()
        if (-not [string]::IsNullOrWhiteSpace([string]$device.entity_id)) {
            $estimates = @((Invoke-RestMethod `
                -Uri "$BackendUrl/api/state-estimates?entity_id=$($device.entity_id)&page_size=10" `
                -Headers $headers -TimeoutSec 15).data)
        }
        $usable = @($estimates | Where-Object {
            $_.status -in @("observed", "derived", "inferred")
        })
        if ($usable.Count -eq 0) {
            $estimateMissing += $entityId
        }
    } catch {
        $stateMissing += "$entityId (detail query failed)"
    }
}

if ($allowedEntities.Count -gt 0) {
    if (-not $haReachable) {
        Write-Check "H3" "FAIL" "Cannot verify entity states because Home Assistant is unreachable."
    } elseif ($badStates.Count -eq 0) {
        Write-Check "H3" "PASS" "All allowlisted entities report a usable state."
    } else {
        Write-Check "H3" "FAIL" "Bad states: $($badStates -join ', ')"
    }

    if ($projectionMissing.Count -eq 0) {
        Write-Check "H4" "PASS" "All allowlisted entities have Arvuno device projections."
    } else {
        Write-Check "H4" "FAIL" "Missing projections: $($projectionMissing -join ', ')"
    }

    if ($stateMissing.Count -eq 0) {
        Write-Check "H5" "PASS" "All projected devices have an observation snapshot."
    } else {
        Write-Check "H5" "FAIL" "Missing observations: $($stateMissing -join ', ')"
    }

    if ($sourceMissing.Count -eq 0) {
        Write-Check "H6" "PASS" "Observation source identity is present."
    } else {
        Write-Check "H6" "FAIL" "Missing source identity: $($sourceMissing -join ', ')"
    }

    if ($stateStale.Count -eq 0) {
        Write-Check "H7" "PASS" "All observations are newer than $MaxStateAgeMinutes minutes."
    } else {
        Write-Check "H7" "FAIL" "Stale observations: $($stateStale -join ', ')"
    }

    if (-not $haReachable) {
        Write-Check "H8" "FAIL" "Cannot verify sensor units because Home Assistant is unreachable."
    } elseif ($unitMissing.Count -eq 0) {
        Write-Check "H8" "PASS" "Sensor units are present."
    } else {
        Write-Check "H8" "FAIL" "Missing units: $($unitMissing -join ', ')"
    }

    if ($estimateMissing.Count -eq 0) {
        Write-Check "H9" "PASS" "All projected devices have a current state estimate."
    } else {
        Write-Check "H9" "FAIL" "Missing state estimates: $($estimateMissing -join ', ')"
    }
}

Write-Check "H10" "MANUAL" "Disconnect the ESP32 Wi-Fi/HA link; confirm unavailable state and event timeline."
Write-Check "H11" "MANUAL" "Restore the link; confirm automatic resync and fresh observations."

Write-Host ""
Write-Host "H10/H11 require a physical disconnect/reconnect test. Record timestamps and entity IDs in the acceptance notes."
