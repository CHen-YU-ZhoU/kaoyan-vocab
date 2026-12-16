$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$projectDir = Join-Path $root 'kaoyan_vocab'
$releaseDir = Join-Path $root 'release'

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

$env:ANDROID_HOME = 'D:\Android\Sdk'
$env:ANDROID_SDK_ROOT = 'D:\Android\Sdk'
$env:JAVA_HOME = 'F:\Program Files\Android\Android Studio\jbr'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"

Write-Host "Mapping $drive -> $projectDir (to avoid Windows Dart gen_snapshot non-ASCII path bug)..." -ForegroundColor Cyan
subst $drive $projectDir
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$buildExit = 1
try {
    Push-Location "$drive\"
    flutter pub get
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $localProps = Join-Path "$drive\android" 'local.properties'
    @"
sdk.dir=D:\\Android\\Sdk
flutter.sdk=F:\\flutter
flutter.buildMode=release
flutter.versionName=1.0.0
flutter.versionCode=1
"@ | Set-Content -LiteralPath $localProps -Encoding ASCII

    Push-Location "$drive\android"
    .\gradlew.bat assembleRelease
    $buildExit = $LASTEXITCODE
    Pop-Location
    Pop-Location

    if ($buildExit -eq 0) {
        $apkCandidates = @(
            (Join-Path $projectDir 'build\app\outputs\flutter-apk\app-release.apk'),
            (Join-Path $projectDir 'build\app\outputs\apk\release\app-release.apk')
        )
        $apkSource = $apkCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($apkSource) {
            New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
            $dest = Join-Path $releaseDir 'kaoyan_vocab-v1.0.0.apk'
            Copy-Item -Force $apkSource $dest
            Write-Host "APK built successfully: $dest" -ForegroundColor Green
            Get-Item $dest | Select-Object FullName, Length, LastWriteTime
        } else {
            Write-Error 'Gradle succeeded but app-release.apk was not found.'
            $buildExit = 1
        }
    }
} finally {
    while ((Get-Location).Path.StartsWith($drive, [System.StringComparison]::OrdinalIgnoreCase)) {
        Pop-Location
    }
    subst $drive /D | Out-Null
}
exit $buildExit
