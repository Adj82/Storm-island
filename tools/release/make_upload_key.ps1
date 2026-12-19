# Makes the Google Play upload key and android/key.properties (see docs/PLAY_STORE.md).
# Asks for the password on screen, hidden. Never overwrites an existing key or properties file.
param(
    [string]$Keystore = (Join-Path $env:USERPROFILE 'upload-keystore.jks'),
    [string]$Properties = (Join-Path $PSScriptRoot '..\..\android\key.properties')
)
$ErrorActionPreference = 'Stop'

$Properties = [IO.Path]::GetFullPath($Properties)
foreach ($path in $Keystore, $Properties) {
    if (Test-Path -LiteralPath $path) {
        Write-Host "Stopped: $path already exists. Nothing was changed." -ForegroundColor Yellow
        exit 1
    }
}

function Read-Password([string]$prompt) {
    $secure = Read-Host $prompt -AsSecureString
    (New-Object System.Net.NetworkCredential('', $secure)).Password
}

Write-Host ''
Write-Host 'Choose a password for the Storm Island upload key.' -ForegroundColor Cyan
Write-Host 'Use 12 or more letters and numbers, no spaces or symbols, and save it in your password manager.'
Write-Host 'Nothing shows while you type. That is normal.'
Write-Host ''
while ($true) {
    $password = Read-Password 'Password'
    if ($password -cnotmatch '^[A-Za-z0-9]{12,}$') {
        Write-Host 'Please use at least 12 characters, only letters and numbers.' -ForegroundColor Yellow
        continue
    }
    if ($password -cne (Read-Password 'Same password again')) {
        Write-Host 'Those two did not match. Try again.' -ForegroundColor Yellow
        continue
    }
    break
}

# keytool reads the password from the environment, so it never shows in a process list.
$env:UPLOAD_KEY_PASSWORD = $password
try {
    & keytool -genkeypair -keystore $Keystore -storetype PKCS12 -keyalg RSA -keysize 2048 `
        -validity 10000 -alias upload -dname 'CN=Storm Island' `
        -storepass:env UPLOAD_KEY_PASSWORD -keypass:env UPLOAD_KEY_PASSWORD
    if ($LASTEXITCODE -ne 0) { throw 'keytool could not make the key.' }
} finally {
    Remove-Item Env:UPLOAD_KEY_PASSWORD
}

$lines = @(
    "storePassword=$password"
    "keyPassword=$password"
    'keyAlias=upload'
    "storeFile=$($Keystore.Replace('\', '/'))"
)
[IO.File]::WriteAllText($Properties, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding $false))

Write-Host ''
Write-Host 'Done. The upload key is ready.' -ForegroundColor Green
Write-Host "Now back up this file somewhere that is not this laptop: $Keystore"
