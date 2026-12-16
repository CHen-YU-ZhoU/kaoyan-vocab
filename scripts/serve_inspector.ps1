param(
    [int]$Port = 8766
)

$webDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'kaoyan_vocab\build\web_inspector'
if (-not (Test-Path -LiteralPath $webDir)) {
    Write-Error "Inspector web build not found at $webDir. Please run scripts\build_inspector_web.ps1 first."
    exit 1
}

$url = "http://127.0.0.1:$Port/"
Write-Host "Starting Kaoyan Vocab Component Inspector Web App at $url ..." -ForegroundColor Cyan
Write-Host "Press Ctrl+C to stop." -ForegroundColor DarkGray
Start-Process $url
Push-Location $webDir
try {
    python -m http.server $Port --bind 127.0.0.1
} finally {
    Pop-Location
}
