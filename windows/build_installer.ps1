param(
    [string]$FlutterCommand = 'flutter'
)

$ErrorActionPreference = 'Stop'
$repository = Split-Path -Parent $PSScriptRoot

$flutter = Get-Command $FlutterCommand -ErrorAction SilentlyContinue
if (-not $flutter) {
    $fallback = Join-Path $env:USERPROFILE 'develop\flutter\bin\flutter.bat'
    if (Test-Path $fallback) {
        $FlutterCommand = $fallback
        $flutter = Get-Command $FlutterCommand
    } else {
        throw 'Flutter was not found. Add it to PATH or pass -FlutterCommand.'
    }
}

$perlDirectory = 'C:\Strawberry\perl\bin'
if (Test-Path (Join-Path $perlDirectory 'perl.exe')) {
    $env:PATH = "$perlDirectory;$env:PATH"
}

& (Join-Path $PSScriptRoot 'generate_icon.ps1')

Push-Location $repository
try {
    & $flutter.Source build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw 'Flutter Windows release build failed.'
    }
} finally {
    Pop-Location
}

$compilerCandidates = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
)
$compilerCommand = Get-Command ISCC.exe -ErrorAction SilentlyContinue
$compiler = if ($compilerCommand) {
    $compilerCommand.Source
} else {
    $compilerCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $compiler) {
    throw 'Inno Setup 6 was not found. Install JRSoftware.InnoSetup and retry.'
}

$versionLine = Select-String -Path (Join-Path $repository 'pubspec.yaml') `
    -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)' |
    Select-Object -First 1
if (-not $versionLine) {
    throw 'Could not read the app version from pubspec.yaml.'
}
$version = $versionLine.Matches[0].Groups[1].Value
$script = Join-Path $repository 'packaging\windows\Angoon.iss'

& $compiler "/DAppVersion=$version" $script
if ($LASTEXITCODE -ne 0) {
    throw 'Inno Setup failed to create the installer.'
}

Write-Output "Installer created in $repository\build\installer"
