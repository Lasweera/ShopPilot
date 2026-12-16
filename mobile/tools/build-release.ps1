<#
  Builds the ShopPilot apps for release, refusing to continue if the build would ship with a
  development setting. Run from the mobile folder:

    .\tools\build-release.ps1 -ApiBaseUrl https://api.example.com/api/v1 -LicensePublicKey <key> [-Android] [-Windows]

  With neither -Android nor -Windows it builds both.
#>
param(
  [Parameter(Mandatory = $true)][string]$ApiBaseUrl,
  [Parameter(Mandatory = $true)][string]$LicensePublicKey,
  [switch]$Android,
  [switch]$Windows
)
$ErrorActionPreference = 'Stop'
$dev = 'x5vj5BiB3yHfMNIberdp2_JW0rsvljeM64CvT7MYnJM'

if ($ApiBaseUrl -notmatch '^https://') { throw "ApiBaseUrl must start with https:// (got $ApiBaseUrl). Plain http is only for development." }
if ($ApiBaseUrl -match 'localhost|127\.0\.0\.1|10\.0\.2\.2') { throw 'ApiBaseUrl points at this computer.' }
if ($LicensePublicKey -eq $dev) { throw 'That is the development licence key. Use the production key from GET /api/v1/license/status.' }
if ($LicensePublicKey -notmatch '^[A-Za-z0-9_-]{43}$') { throw 'The licence public key should be 43 characters of letters, digits, - and _.' }
if (-not ($Android -or $Windows)) { $Android = $true; $Windows = $true }

if ($Android -and -not (Test-Path 'android\key.properties')) {
  throw 'android\key.properties is missing, so the Android build would be signed with the debug key. See docs/RELEASE.md, "Android signing".'
}

flutter pub get
flutter analyze lib
if ($LASTEXITCODE -ne 0) { throw 'flutter analyze found problems.' }
flutter test
if ($LASTEXITCODE -ne 0) { throw 'The tests failed.' }

$defines = @("--dart-define=API_BASE_URL=$ApiBaseUrl", "--dart-define=LICENSE_PUBLIC_KEY=$LicensePublicKey")
if ($Android) { flutter build apk --release @defines; if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }; flutter build appbundle --release @defines; if ($LASTEXITCODE -ne 0) { throw 'App bundle build failed.' } }
if ($Windows) { flutter build windows --release @defines; if ($LASTEXITCODE -ne 0) { throw 'Windows build failed.' } }
Write-Host 'Done. Outputs: build\app\outputs\flutter-apk, build\app\outputs\bundle\release, build\windows\x64\runner\Release'
