# Builds the Google Play bundle (.aab).
#
# The Play build differs from the GitHub APK: no REQUEST_INSTALL_PACKAGES
# permission, no self-updater, no YouTube extraction. The switch is the Gradle
# property `play`, passed through Flutter's -P option.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

flutter build appbundle --release -Pplay=true
if ($LASTEXITCODE -ne 0) { throw 'flutter build appbundle failed' }

# Refuse to hand over a bundle that still carries the installer permission.
$manifest = 'build\app\intermediates\merged_manifests\release\processReleaseManifest\AndroidManifest.xml'
if (Select-String -Path $manifest -Pattern 'REQUEST_INSTALL_PACKAGES' -Quiet) {
    throw "$manifest still declares REQUEST_INSTALL_PACKAGES - this is not a Play build."
}
if (-not (Select-String -Path $manifest -Pattern 'STORE_BUILD' -Quiet)) {
    throw "$manifest has no STORE_BUILD flag - this is not a Play build."
}
# Google's test App ID serves no paying ads; shipping it earns nothing.
if (Select-String -Path $manifest -Pattern 'ca-app-pub-3940256099942544' -Quiet) {
    throw "$manifest still uses Google's test AdMob App ID - set admobAppId in android/app/build.gradle.kts."
}
Write-Host 'Manifest check passed: no REQUEST_INSTALL_PACKAGES, STORE_BUILD set.'
Write-Host 'Upload: build\app\outputs\bundle\release\app-release.aab'
