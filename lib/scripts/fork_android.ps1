param(
    [switch]$Dev,
    [switch]$ForSigningJob,
    [string]$KeyDirectory = 'D:\CodePack\Keystore\PiliPlus'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/../.."
if ((git rev-parse --is-shallow-repository) -ne 'false') {
    throw 'Full git history required. Run git fetch --unshallow first.'
}
if (git status --porcelain --untracked-files=no) {
    throw 'Commit tracked changes before building a release.'
}
$hash = (git rev-parse HEAD).Trim()
$code = (git rev-list --count HEAD).Trim()
$version = (Select-String '^version:\s*(\d+\.\d+\.\d+)' pubspec.yaml).Matches[0].Groups[1].Value
$name = "$version-$($hash.Substring(0,9))"
$time = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$options = @()
if ($Dev) { $options += @('--android-project-arg', 'dev=1') }
if (!$ForSigningJob) { $options += @('--target-platform', 'android-arm64') }
flutter build apk --release --no-pub --split-per-abi @options `
    "--build-name=$name" "--build-number=$code" `
    "--dart-define=pili.name=$name" "--dart-define=pili.code=$code" `
    "--dart-define=pili.hash=$hash" "--dart-define=pili.time=$time"

if ($ForSigningJob) { return }
$signer = "$env:ANDROID_HOME\build-tools\36.0.0\apksigner.bat"
$channel = if ($Dev) { 'dev' } else { 'android' }
$out = "build/signed/PiliPlus_${channel}_${name}+${code}_arm64-v8a.apk"
New-Item -ItemType Directory -Force build/signed | Out-Null
$credential = Import-Clixml "$KeyDirectory\signing.credential.xml"
try {
    $env:PILI_SIGN_PASSWORD = $credential.GetNetworkCredential().Password
    & $signer sign --ks "$KeyDirectory\piliplus-release.p12" --ks-key-alias piliplus `
        --ks-pass env:PILI_SIGN_PASSWORD --out $out build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
} finally {
    $env:PILI_SIGN_PASSWORD = $null
}
& $signer verify --verbose --print-certs $out
Get-FileHash $out
