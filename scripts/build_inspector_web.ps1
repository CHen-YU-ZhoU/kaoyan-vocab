$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$projectDir = Join-Path $root 'kaoyan_vocab'

$drive = $null
foreach ($letter in @('V', 'W', 'Y', 'Z', 'K', 'M')) {
    if (-not (Test-Path "${letter}:\")) {
        $drive = "${letter}:"
        break
    }
}
if (-not $drive) {
    Write-Error 'No available drive letter found for temporary ASCII subst mapping.'
    exit 1
}

Write-Host "Mapping $drive -> $projectDir ..." -ForegroundColor Cyan
subst $drive $projectDir
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$buildExit = 1
try {
    Push-Location "$drive\"
    Write-Host 'Building Kaoyan Vocab Component Inspector Web App...' -ForegroundColor Cyan
    flutter build web --release --dart-define=INSPECT_UI=true -o "$drive\build\web_inspector"
    $buildExit = $LASTEXITCODE
    Pop-Location

    if ($buildExit -eq 0) {
        $indexPath = Join-Path $projectDir 'build\web_inspector\index.html'
        if (Test-Path -LiteralPath $indexPath) {
            $html = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8
            $html = $html -replace '<title>考研词卡</title>', '<title>考研词卡 · 组件审查版</title>'
            Set-Content -LiteralPath $indexPath -Value $html -Encoding UTF8 -NoNewline
        }
        Write-Host "Inspector Web build ready: $(Join-Path $projectDir 'build\web_inspector')" -ForegroundColor Green
    }
} finally {
    while ((Get-Location).Path.StartsWith($drive, [System.StringComparison]::OrdinalIgnoreCase)) {
        Pop-Location
    }
    subst $drive /D | Out-Null
}
exit $buildExit
