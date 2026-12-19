$ErrorActionPreference = "SilentlyContinue"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$RunDir = Join-Path $ProjectRoot "tmp\run"

foreach ($name in @("backend", "frontend")) {
    $pidPath = Join-Path $RunDir "$name.pid"
    if (-not (Test-Path -LiteralPath $pidPath)) {
        Write-Host "$name is not managed by start-all.ps1."
        continue
    }

    $processId = [int](Get-Content -LiteralPath $pidPath -Raw)
    $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
    if ($null -eq $process) {
        Write-Host "$name process $processId is already stopped."
    } else {
        & taskkill /PID $processId /T /F | Out-Null
        Write-Host "Stopped $name process tree (PID $processId)."
    }
    Remove-Item -LiteralPath $pidPath -Force
}
