param(
    [string]$BaseUrl = "",
    [string]$Token = "",
    [string]$Filter = "",
    [switch]$AsJson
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
if ([string]::IsNullOrWhiteSpace($BaseUrl)) {
    $BaseUrl = $envValues["ARVUNO_HOME_ASSISTANT_URL"]
}
if ([string]::IsNullOrWhiteSpace($Token)) {
    $Token = $envValues["ARVUNO_HOME_ASSISTANT_TOKEN"]
}
if ([string]::IsNullOrWhiteSpace($BaseUrl) -or [string]::IsNullOrWhiteSpace($Token)) {
    throw "Home Assistant URL and token are required. Pass -BaseUrl and -Token or set them in .env."
}

$BaseUrl = $BaseUrl.TrimEnd("/")
$headers = @{ Authorization = "Bearer $Token" }
$states = Invoke-RestMethod -Uri "$BaseUrl/api/states" -Headers $headers -TimeoutSec 15

$items = @($states | Where-Object {
    if ([string]::IsNullOrWhiteSpace($Filter)) {
        return $true
    }
    $entityId = [string]$_.entity_id
    $friendlyName = [string]$_.attributes.friendly_name
    return $entityId -like "*$Filter*" -or $friendlyName -like "*$Filter*"
})

if ($AsJson) {
    $payload = @($items | ForEach-Object {
        [pscustomobject]@{
            entity_id = $_.entity_id
            friendly_name = $_.attributes.friendly_name
            state = $_.state
            unit_of_measurement = $_.attributes.unit_of_measurement
            device_class = $_.attributes.device_class
            last_updated = $_.last_updated
        }
    })
    ConvertTo-Json -InputObject $payload -Depth 4
    exit 0
}

$rows = @($items | ForEach-Object {
    [pscustomobject]@{
        entity_id = $_.entity_id
        friendly_name = $_.attributes.friendly_name
        state = $_.state
        unit = $_.attributes.unit_of_measurement
        device_class = $_.attributes.device_class
        last_updated = $_.last_updated
    }
})

if ($rows.Count -eq 0) {
    Write-Host "No Home Assistant entities matched."
    exit 0
}

$rows | Sort-Object entity_id | Format-Table -AutoSize

$ids = @($items | ForEach-Object { $_.entity_id } | Sort-Object -Unique)
$allowlist = ConvertTo-Json -InputObject $ids -Compress
Write-Host ""
Write-Host "Suggested allowlist:"
Write-Host "ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS=$allowlist"
