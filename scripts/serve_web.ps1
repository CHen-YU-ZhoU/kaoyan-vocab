param(
    [int]$Port = 8765
)

$webDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'kaoyan_vocab\build\web'
if (-not (Test-Path -LiteralPath $webDir)) {
    Write-Error "Web build not found at $webDir. Please run 'flutter build web' inside kaoyan_vocab first."
    exit 1
}

$url = "http://127.0.0.1:$Port/"
Write-Host "Starting Kaoyan Vocab Web App at $url ..." -ForegroundColor Cyan
Write-Host "Press Ctrl+C to stop." -ForegroundColor DarkGray
Start-Process $url
Push-Location $webDir
try {
    python -m http.server $Port --bind 127.0.0.1
} finally {
    Pop-Location
}
