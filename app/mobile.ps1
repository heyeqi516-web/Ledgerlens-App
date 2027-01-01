# Use a child process (pwsh -File) so the project environment ends with it.
[CmdletBinding()]
param(
    [ValidateSet('check', 'schedule', 'lint', 'live', 'apk', 'probe', 'publish', 'run')]
    [string] $Action = 'check',
    [string] $DeviceId,
    [ValidateSet('android-arm64', 'android-x64', 'universal')]
    [string] $Architecture = 'android-arm64',
    [ValidateSet('Classic', 'G')]
    [string] $Edition = 'Classic',
    [string] $SpeechPack,
    [string] $ModelScopePack,
    [switch] $Offline
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$sdk = Join-Path $PSScriptRoot '..\private\sdk'
if (Test-Path -LiteralPath "$sdk\flutter\bin\flutter.bat") {
    $sdk = (Resolve-Path -LiteralPath $sdk).Path
    $env:JAVA_HOME = "$sdk\jdk"
    $env:ANDROID_HOME = "$sdk\android"
    $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
    $env:ANDROID_USER_HOME = "$sdk\android-user"
    $env:GRADLE_USER_HOME = "$sdk\gradle"
    $env:PUB_CACHE = "$sdk\pub"
    $env:FLUTTER_ROOT = "$sdk\flutter"
    $env:Path = "$sdk\flutter\bin;$sdk\jdk\bin;$sdk\android\platform-tools;$env:Path"
}
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
if ($Action -eq 'run' -and [string]::IsNullOrWhiteSpace($DeviceId)) {
    throw 'Supply -DeviceId from adb devices to choose the target.'
}

function Test-LedgerSchedule {
    $production = @('android/app/src/main/kotlin/dev/sierror/ledger/BillSchedule.kt','android/app/src/main/kotlin/dev/sierror/ledger/PaymentParser.kt')
    $tests = @('android/app/src/test/kotlin/dev/sierror/ledger/BillScheduleTest.kt','android/app/src/test/kotlin/dev/sierror/ledger/PaymentParserTest.kt')
    $production += 'android/app/src/main/kotlin/dev/sierror/ledger/SpeechArchive.kt'
    $production += 'android/app/src/main/kotlin/dev/sierror/ledger/SpeechSources.kt'
    $tests += 'android/app/src/test/kotlin/dev/sierror/ledger/SpeechSourcesTest.kt'
    $tests += 'android/app/src/test/kotlin/dev/sierror/ledger/SpeechArchiveTest.kt'
    $production += 'android/app/src/main/kotlin/dev/sierror/ledger/UpdateAsset.kt'
    $tests += 'android/app/src/test/kotlin/dev/sierror/ledger/UpdateAssetTest.kt'
    $output = Join-Path $PSScriptRoot 'build/ledger-tests'
    New-Item -Path $output -ItemType Directory -Force | Out-Null
    $jar = Join-Path $output 'schedule.jar'
    $speechLibs = @(Get-ChildItem -Path "$output/speech-libs/*.jar" -File -ErrorAction SilentlyContinue)
    if ($speechLibs.Count -lt 2) {
        throw 'Build the Android app once to prepare the speech archive dependencies.'
    }
    $speechPath = $speechLibs.FullName -join [IO.Path]::PathSeparator
    if (Get-Command 'kotlinc' -ErrorAction SilentlyContinue) {
        kotlinc $production $tests -jvm-target 17 -classpath $speechPath -include-runtime -d $jar
        if ($LASTEXITCODE -ne 0) { throw 'Schedule test compilation failed.' }
        $runtimePath = $jar
    } else {
        # Use the Kotlin compiler bundled with the exact Gradle distribution
        # specified by this project. This path performs no downloads.
        $cache = if ($env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME } else { Join-Path $HOME '.gradle' }
        $version = (Select-String 'gradle-([\d.]+)-(all|bin)\.zip' 'android/gradle/wrapper/gradle-wrapper.properties').Matches[0]
        $distribution = $version.Value.Replace('.zip', '')
        $lib = Get-ChildItem -Path "$cache/wrapper/dists/$distribution/*/gradle-$($version.Groups[1].Value)/lib" -Directory -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
        if (!$lib) { throw 'Build the APK once to obtain the Gradle distribution or install kotlinc.' }
        $stdlib = Get-ChildItem -Path "$lib/kotlin-stdlib-[0-9]*.jar" -File | Select-Object -First 1 -ExpandProperty FullName
        if (!$stdlib) { throw 'The Gradle distribution does not contain kotlin-stdlib.' }
        java -cp "$lib/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -jvm-target 17 -no-stdlib -no-reflect -cp "$stdlib$([IO.Path]::PathSeparator)$speechPath" -d $jar $production $tests
        if ($LASTEXITCODE -ne 0) { throw 'Schedule test compilation failed.' }
        $runtimePath = "$jar$([IO.Path]::PathSeparator)$stdlib"
    }
    $runtimePath += "$([IO.Path]::PathSeparator)$speechPath"
    java -cp $runtimePath dev.sierror.ledger.BillScheduleTestKt
    if ($LASTEXITCODE -ne 0) { throw 'Schedule checks failed.' }
    $packOptions = @()
    if ($SpeechPack) { $packOptions += (Resolve-Path -LiteralPath $SpeechPack).Path }
    if ($ModelScopePack) {
        if (!$SpeechPack) { throw 'Supply -SpeechPack with -ModelScopePack to compare both archives.' }
        $packOptions += (Resolve-Path -LiteralPath $ModelScopePack).Path
    }
    java -cp $runtimePath dev.sierror.ledger.SpeechSourcesTestKt
    if ($LASTEXITCODE -ne 0) { throw 'Speech download source checks failed.' }
    java -cp $runtimePath dev.sierror.ledger.SpeechArchiveTestKt @packOptions
    if ($LASTEXITCODE -ne 0) { throw 'Speech archive checks failed.' }
    java -cp $runtimePath dev.sierror.ledger.UpdateAssetTestKt
    if ($LASTEXITCODE -ne 0) { throw 'Update asset checks failed.' }
}

if ($Action -eq 'lint') {
    # Flutter regenerates local.properties when building on Windows. Escape
    # only the drive colon for Android Lint, preserving the Java property value.
    $properties = Join-Path $PSScriptRoot 'android/local.properties'
    if ($IsWindows -and (Test-Path -LiteralPath $properties)) {
        $original = [IO.File]::ReadAllText($properties)
        $escaped = $original -creplace '(?m)^((?:sdk\.dir|flutter\.sdk)=[a-zA-Z]):(?=\\\\)', '${1}\:'
        if ($escaped -cne $original) {
            [IO.File]::WriteAllText($properties, $escaped)
        }
    }
    Set-Location -LiteralPath (Join-Path $PSScriptRoot 'android')
    $wrapper = if ($IsWindows) { '.\gradlew.bat' } else { './gradlew' }
    $params = @(':app:lintRelease', '--max-workers=2', '--no-parallel')
    if ($Offline) { $params += '--offline' }
    if ($Architecture -ne 'universal') { $params += "-Ptarget-platform=$Architecture" }
    & $wrapper @params
    exit $LASTEXITCODE
}
if ($Action -eq 'schedule') {
    Test-LedgerSchedule
    exit 0
}
if ($Offline -and $Action -eq 'live') {
    throw 'Live quotes need a network connection.'
}
$fetch = @('pub', 'get')
if ($Offline) { $fetch += '--offline' }
flutter @fetch
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$editionArgs = @()
if ($Action -eq 'probe') { $editionArgs += '--dart-define=LEDGER_PROBE=true' }
if ($Action -eq 'publish') {
    if ($Architecture -ne 'android-arm64') { throw 'Distribution builds require -Architecture android-arm64' }
    foreach ($name in @('LEDGER_KEYSTORE','LEDGER_STORE_PASSWORD','LEDGER_KEY_ALIAS','LEDGER_KEY_PASSWORD')) {
        if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) { throw "Missing $name" }
    }
    if (-not (Test-Path -LiteralPath $env:LEDGER_KEYSTORE -PathType Leaf)) { throw 'Keystore not found' }
    $editionArgs += '--dart-define=LEDGER_PUBLISH=true'
}
if ($Edition -eq 'G') { $editionArgs += '--dart-define=LEDGER_G=true' }
switch ($Action) {
    'check' {
        flutter analyze --no-pub
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        flutter test --no-pub --reporter expanded
    }
    'live' {
        flutter test --no-pub --reporter expanded --dart-define=LEDGER_LIVE_FIAT=true --dart-define=LEDGER_LIVE_COINS=true test/quotes_live_test.dart
    }
    'run' { flutter run -d $DeviceId --debug --no-pub --target=lib/main.dart @editionArgs }
    { $_ -in 'apk', 'probe', 'publish' } {
        $target = if ($Architecture -eq 'universal') { 'android-arm64,android-x64' } else { $Architecture }
        $entry = if ($Action -eq 'probe') { 'tool/frame_probe.dart' } else { 'lib/main.dart' }
        flutter build apk --release --target-platform $target --no-pub "--target=$entry" @editionArgs
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $version = (Select-String '^version:\s*([\d.]+)\+' 'pubspec.yaml').Matches[0].Groups[1].Value
        $suffix = if ($Action -eq 'probe') { '-probe' } elseif ($Action -eq 'publish') { '-signed' } else { '' }
        $brand = if ($Edition -eq 'G') { 'Ledger-G' } else { 'Ledger' }
        $product = Join-Path $PSScriptRoot "build/$brand-$version-$Architecture$suffix.apk"
        Copy-Item -LiteralPath 'build/app/outputs/flutter-apk/app-release.apk' -Destination $product
        Get-FileHash -LiteralPath $product | Format-List Path, Hash
    }
}
exit $LASTEXITCODE
