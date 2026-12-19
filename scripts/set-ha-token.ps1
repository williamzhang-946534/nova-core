param(
    [string]$BaseUrl = "",
    [securestring]$Token
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$EnvPath = Join-Path $ProjectRoot ".env"

if (-not (Test-Path -LiteralPath $EnvPath)) {
    throw ".env not found at $EnvPath. Copy .env.example to .env first."
}

if ($null -eq $Token) {
    $secureToken = Read-Host "Home Assistant long-lived access token" -AsSecureString
} else {
    $secureToken = $Token
}

$plainToken = [System.Net.NetworkCredential]::new("", $secureToken).Password
if ([string]::IsNullOrWhiteSpace($plainToken)) {
    throw "Token cannot be empty."
}

$updatedUrl = $BaseUrl.TrimEnd("/")
$lines = Get-Content -LiteralPath $EnvPath
$updated = @(
    foreach ($line in $lines) {
        if ($line -match "^ARVUNO_HOME_ASSISTANT_TOKEN=") {
            "ARVUNO_HOME_ASSISTANT_TOKEN=$plainToken"
        } elseif ($updatedUrl -and $line -match "^ARVUNO_HOME_ASSISTANT_URL=") {
            "ARVUNO_HOME_ASSISTANT_URL=$updatedUrl"
        } else {
            $line
        }
    }
)

[System.IO.File]::WriteAllLines(
    $EnvPath,
    $updated,
    [System.Text.UTF8Encoding]::new($false)
)

Write-Host "Updated ARVUNO_HOME_ASSISTANT_TOKEN in .env."
if ($updatedUrl) {
    Write-Host "Updated ARVUNO_HOME_ASSISTANT_URL to $updatedUrl."
}
Write-Host "Restart Arvuno with .\scripts\start-all.ps1 to apply."
