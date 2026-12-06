$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "..\scripts\PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "..\scripts\PowerShell-MCP-Presentation.psm1") -Force
. (Join-Path $PSScriptRoot "..\scripts\Setup-PowerShell-MCP.ps1") -LoadFunctionsOnly

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

$powerShellExecutable = [string](Get-Process -Id $PID).Path
$originalPowerShellOverride = $env:POWERSHELL_MCP_EXECUTABLE
try {
    $env:POWERSHELL_MCP_EXECUTABLE = $powerShellExecutable
    $selectedEngine = Resolve-PowerShellMcpExecutable
    Assert-True ($selectedEngine -eq [IO.Path]::GetFullPath($powerShellExecutable)) "Le chemin PowerShell explicite de l'utilisateur n'a pas été utilisé."
    $env:POWERSHELL_MCP_EXECUTABLE = Join-Path $PSHOME "missing-pwsh.exe"
    $invalidOverrideRejected = $false
    try { Resolve-PowerShellMcpExecutable | Out-Null } catch { $invalidOverrideRejected = $true }
    Assert-True $invalidOverrideRejected "Un chemin PowerShell explicite invalide n'a pas produit d'erreur claire."
    Remove-Item Env:POWERSHELL_MCP_EXECUTABLE -ErrorAction SilentlyContinue
    $selectedEngine = Resolve-PowerShellMcpExecutable -CandidatePaths @($powerShellExecutable)
    Assert-True ($selectedEngine -eq [IO.Path]::GetFullPath($powerShellExecutable)) "La résolution PowerShell depuis le chemin disponible a échoué."
}
finally {
    if ($null -eq $originalPowerShellOverride) { Remove-Item Env:POWERSHELL_MCP_EXECUTABLE -ErrorAction SilentlyContinue }
    else { $env:POWERSHELL_MCP_EXECUTABLE = $originalPowerShellOverride }
}


$uacCancellation = [System.ComponentModel.Win32Exception]::new(1223)
Assert-True ((Get-PowerShellMcpStartProcessFailureExitCode -Exception $uacCancellation) -eq 1223) "L'annulation de l'élévation UAC n'est pas identifiée."
$launchFailure = [InvalidOperationException]::new("Échec simulé du lancement")
Assert-True ((Get-PowerShellMcpStartProcessFailureExitCode -Exception $launchFailure) -eq 1) "Une erreur de lancement générique doit produire un code d'échec explicite."

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$componentManifestPath = Join-Path $repositoryRoot "scripts\component-versions.json"
$componentManifest = Get-Content -LiteralPath $componentManifestPath -Raw | ConvertFrom-Json
Assert-True ($componentManifest.schemaVersion -eq 1) "Le schéma du manifeste de versions est invalide."
Assert-True ($componentManifest.tunnelClient.tag -match "^v\d+\.\d+\.\d+$" -and $componentManifest.tunnelClient.version -eq $componentManifest.tunnelClient.tag.Substring(1)) "Le tag ou la version du client tunnel est invalide."
Assert-True ($componentManifest.tunnelClient.releaseUrl -eq "https://github.com/openai/tunnel-client/releases/tag/$($componentManifest.tunnelClient.tag)") "La release du client tunnel ne pointe pas vers le dépôt officiel."
foreach ($architectureName in @("amd64", "arm64")) {
    $manifestAsset = $componentManifest.tunnelClient.assets.$architectureName
    $expectedAssetName = "tunnel-client-$($componentManifest.tunnelClient.tag)-windows-$architectureName.zip"
    $expectedAssetUrl = "https://github.com/openai/tunnel-client/releases/download/$($componentManifest.tunnelClient.tag)/$expectedAssetName"
    Assert-True ($manifestAsset.fileName -eq $expectedAssetName -and $manifestAsset.url -eq $expectedAssetUrl) "L'archive tunnel $architectureName ne correspond pas à sa version."
    Assert-True ($manifestAsset.sha256 -match "^[A-Fa-f0-9]{64}$") "Le SHA-256 tunnel $architectureName est invalide."
}
foreach ($nodeLine in $componentManifest.node.latestLtsVersions) {
    Assert-True ($componentManifest.node.ltsMajors -contains $nodeLine.major) "Une version Node.js suivie ne correspond pas à une ligne LTS active."
    Assert-True ($nodeLine.version -match "^$($nodeLine.major)\.\d+\.\d+$") "Une version Node.js suivie est invalide."
}

function ConvertTo-KeyInfo {
    param([ConsoleKey]$Key, [char]$Character = [char]0)
    return [pscustomobject]@{ Key = $Key; KeyChar = $Character }
}

function Convert-SecureStringToPlainText {
    param([Security.SecureString]$Value)
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ("powershell-mcp-ci-" + [guid]::NewGuid().ToString("N"))
[void](New-Item -ItemType Directory -Path $temporaryRoot)
. (Join-Path $PSScriptRoot "..\scripts\Update-PowerShell-MCP.ps1") -RuntimeRoot $temporaryRoot -AppRoot $temporaryRoot -ModulePath (Join-Path $PSScriptRoot "..\scripts\PowerShell-MCP-Windows.psm1") -LoadFunctionsOnly
try {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $releaseRequiredEntries = @(
        "Setup.cmd", "Start.cmd", "package.json", "package-lock.json",
        "scripts/Setup-PowerShell-MCP.ps1", "scripts/Start-PowerShell-MCP.ps1",
        "scripts/PowerShell-MCP-Windows.psm1", "scripts/PowerShell-MCP-Presentation.psm1",
        "scripts/Update-PowerShell-MCP.ps1", "scripts/component-versions.json", "src/server.mjs"
    )
    $releasePrefix = "PowerShell-MCP-Windows-9.9.9/"
    $releaseArchivePath = Join-Path $temporaryRoot "release-valid.zip"
    $releaseStream = [IO.File]::Open($releaseArchivePath, [IO.FileMode]::CreateNew)
    $releaseArchive = [IO.Compression.ZipArchive]::new($releaseStream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($entryName in $releaseRequiredEntries) {
            $entry = $releaseArchive.CreateEntry($releasePrefix + $entryName)
            $writer = [IO.StreamWriter]::new($entry.Open(), [Text.Encoding]::UTF8)
            try {
                if ($entryName -eq "package.json") { $writer.Write('{"version":"9.9.9"}') }
                elseif ($entryName -eq "package-lock.json") { $writer.Write('{"name":"fixture","version":"9.9.9","lockfileVersion":3,"requires":true,"packages":{}}') }
                else { $writer.Write("fixture") }
            }
            finally { $writer.Dispose() }
        }
    }
    finally { $releaseArchive.Dispose(); $releaseStream.Dispose() }
    $releaseExtractedRoot = Join-Path $temporaryRoot "release-extracted"
    New-Item -ItemType Directory -Path $releaseExtractedRoot | Out-Null
    Expand-VerifiedReleaseArchive -ArchivePath $releaseArchivePath -Destination $releaseExtractedRoot -Version "9.9.9"
    Assert-True (Test-Path -LiteralPath (Join-Path $releaseExtractedRoot "scripts/Update-PowerShell-MCP.ps1") -PathType Leaf) "L'extraction contrôlée d'une Release valide a échoué."

    $updateRuntimeRoot = Join-Path $temporaryRoot "portable-update-fixture"
    New-Item -ItemType Directory -Path (Join-Path $updateRuntimeRoot "scripts"), (Join-Path $updateRuntimeRoot "src"), (Join-Path $updateRuntimeRoot "bin"), (Join-Path $updateRuntimeRoot "profiles"), (Join-Path $updateRuntimeRoot "state"), (Join-Path $updateRuntimeRoot "temp"), (Join-Path $updateRuntimeRoot ".powershell-mcp-data"), (Join-Path $updateRuntimeRoot "node_modules") -Force | Out-Null
    foreach ($file in @(
        @{ Path = "package.json"; Content = '{"version":"0.1.21"}' },
        @{ Path = "package-lock.json"; Content = '{"name":"fixture","version":"0.1.21","lockfileVersion":3,"requires":true,"packages":{}}' },
        @{ Path = ".npmrc"; Content = "old-config" },
        @{ Path = "Setup.cmd"; Content = "old-setup" },
        @{ Path = "Start.cmd"; Content = "old-start" },
        @{ Path = ".powershell-mcp-data/config.json"; Content = '{"tunnelId":"tunnel_fixture","profile":"powershell-recovery"}' },
        @{ Path = ".powershell-mcp-data/secrets/control-plane-api-key.dpapi"; Content = "dpapi-fixture" },
        @{ Path = "profiles/profile.fixture"; Content = "profile-fixture" },
        @{ Path = "state/state.fixture"; Content = "state-fixture" },
        @{ Path = "bin/tunnel-client.exe"; Content = "old-tunnel" },
        @{ Path = "node_modules/old.fixture"; Content = "old-module" },
        @{ Path = "scripts/old.fixture"; Content = "old-script" },
        @{ Path = "src/old.fixture"; Content = "old-source" }
    )) {
        $targetPath = Join-Path $updateRuntimeRoot $file.Path
        New-Item -ItemType Directory -Path (Split-Path -Parent $targetPath) -Force | Out-Null
        [IO.File]::WriteAllText($targetPath, $file.Content)
    }
    New-Item -ItemType Directory -Path (Join-Path $releaseExtractedRoot "scripts"), (Join-Path $releaseExtractedRoot "src"), (Join-Path $releaseExtractedRoot "node_modules") -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $releaseExtractedRoot "src/new.fixture"), "new-source")
    [IO.File]::WriteAllText((Join-Path $releaseExtractedRoot "node_modules/new.fixture"), "new-module")
    [IO.File]::WriteAllText((Join-Path $releaseExtractedRoot "Setup.cmd"), "new-setup")
    [IO.File]::WriteAllText((Join-Path $releaseExtractedRoot "Start.cmd"), "new-start")
    $fakeNpmPath = Join-Path $temporaryRoot "npm-fixture.cmd"
    [IO.File]::WriteAllText($fakeNpmPath, ("@echo off" + [Environment]::NewLine + "exit /b 0" + [Environment]::NewLine), [Text.Encoding]::ASCII)
    function Get-TunnelClientUpdateBinary {
        param([string]$ExtractedRoot, [string]$StageRoot)
        $null = $ExtractedRoot
        $stagedBinary = Join-Path $StageRoot "tunnel-client.exe"
        [IO.File]::WriteAllText($stagedBinary, "new-tunnel")
        return $stagedBinary
    }
    try {
        $script:NpmPath = $fakeNpmPath
        $updateStageRoot = Join-Path $updateRuntimeRoot "temp/update-stage"
        New-Item -ItemType Directory -Path $updateStageRoot -Force | Out-Null
        Install-VerifiedRelease -ExtractedRoot $releaseExtractedRoot -StageRoot $updateStageRoot -RuntimeRoot $updateRuntimeRoot
        $updatedPackage = Get-Content -LiteralPath (Join-Path $updateRuntimeRoot "package.json") -Raw | ConvertFrom-Json
        Assert-True ($updatedPackage.version -eq "9.9.9") "Le runtime portable n'a pas reçu la version préparée."
        Assert-True ((Get-Content -LiteralPath (Join-Path $updateRuntimeRoot ".powershell-mcp-data/config.json") -Raw).Contains("tunnel_fixture")) "La mise à jour a modifié la configuration locale."
        Assert-True ((Get-Content -LiteralPath (Join-Path $updateRuntimeRoot ".powershell-mcp-data/secrets/control-plane-api-key.dpapi") -Raw) -eq "dpapi-fixture") "La mise à jour a modifié le secret DPAPI."
        Assert-True ((Get-Content -LiteralPath (Join-Path $updateRuntimeRoot "profiles/profile.fixture") -Raw) -eq "profile-fixture") "La mise à jour a supprimé les profils."
        Assert-True ((Get-Content -LiteralPath (Join-Path $updateRuntimeRoot "state/state.fixture") -Raw) -eq "state-fixture") "La mise à jour a supprimé l'état local."
        Assert-True ((Get-Content -LiteralPath (Join-Path $updateRuntimeRoot "bin/tunnel-client.exe") -Raw) -eq "new-tunnel") "La mise à jour n'a pas remplacé tunnel-client."
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $updateRuntimeRoot "scripts/old.fixture"))) "Un ancien fichier applicatif est resté dans le dossier scripts remplacé."
        Assert-True (Test-Path -LiteralPath (Join-Path $updateRuntimeRoot "node_modules/new.fixture") -PathType Leaf) "Les dépendances préparées ne sont pas arrivées dans le runtime portable."
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $updateRuntimeRoot "node_modules/old.fixture"))) "Les anciennes dépendances n'ont pas été remplacées."
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $updateRuntimeRoot "src/old.fixture"))) "Un ancien fichier serveur est resté dans le dossier src remplacé."
    }
    finally {
        Remove-Item Function:\Get-TunnelClientUpdateBinary -ErrorAction SilentlyContinue
        Import-Module -Name (Join-Path $PSScriptRoot "..\scripts\PowerShell-MCP-Windows.psm1") -Force
    }

    $traversalArchivePath = Join-Path $temporaryRoot "release-traversal.zip"
    $traversalStream = [IO.File]::Open($traversalArchivePath, [IO.FileMode]::CreateNew)
    $traversalArchive = [IO.Compression.ZipArchive]::new($traversalStream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $traversalEntry = $traversalArchive.CreateEntry($releasePrefix + "../escape.txt")
        $traversalWriter = [IO.StreamWriter]::new($traversalEntry.Open(), [Text.Encoding]::UTF8)
        $traversalWriter.Write("escape")
        $traversalWriter.Dispose()
        foreach ($entryName in $releaseRequiredEntries) {
            $entry = $traversalArchive.CreateEntry($releasePrefix + "safe/" + $entryName)
            $writer = [IO.StreamWriter]::new($entry.Open(), [Text.Encoding]::UTF8)
            $writer.Write("fixture")
            $writer.Dispose()
        }
    }
    finally { $traversalArchive.Dispose(); $traversalStream.Dispose() }
    $traversalRejected = $false
    try {
        Expand-VerifiedReleaseArchive -ArchivePath $traversalArchivePath -Destination (Join-Path $temporaryRoot "release-traversal-extracted") -Version "9.9.9"
    }
    catch { $traversalRejected = $true }
    Assert-True $traversalRejected "Une archive contenant un chemin relatif sortant a été acceptée."

    $zipSourceDirectory = Join-Path $temporaryRoot "zip-source"
    $zipReleaseDirectory = Join-Path $zipSourceDirectory "release"
    New-Item -ItemType Directory -Path $zipReleaseDirectory -Force | Out-Null
    $zipEntryPath = Join-Path $zipReleaseDirectory "tunnel-client.exe"
    [IO.File]::WriteAllText($zipEntryPath, "tunnel-client-fixture")
    $zipArchivePath = Join-Path $temporaryRoot "tunnel-client.zip"
    [System.IO.Compression.ZipFile]::CreateFromDirectory($zipSourceDirectory, $zipArchivePath)
    $expectedZipEntryDigest = (Get-FileHash -LiteralPath $zipEntryPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $actualZipEntryDigest = Get-ZipEntrySha256 -ArchivePath $zipArchivePath -EntryName "tunnel-client.exe"
    Assert-True ($actualZipEntryDigest -eq $expectedZipEntryDigest) "Le SHA-256 de l'entrée tunnel-client.exe dans le ZIP est incorrect."

    $missingZipSource = Join-Path $temporaryRoot "zip-missing-source"
    New-Item -ItemType Directory -Path $missingZipSource | Out-Null
    [IO.File]::WriteAllText((Join-Path $missingZipSource "other.txt"), "other")
    $missingZipPath = Join-Path $temporaryRoot "missing-tunnel.zip"
    [System.IO.Compression.ZipFile]::CreateFromDirectory($missingZipSource, $missingZipPath)
    $missingZipEntryRejected = $false
    try { Get-ZipEntrySha256 -ArchivePath $missingZipPath -EntryName "tunnel-client.exe" | Out-Null }
    catch { $missingZipEntryRejected = $true }
    Assert-True $missingZipEntryRejected "Une archive sans tunnel-client.exe a été acceptée."

    $duplicateZipSource = Join-Path $temporaryRoot "zip-duplicate-source"
    New-Item -ItemType Directory -Path (Join-Path $duplicateZipSource "first") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $duplicateZipSource "second") -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $duplicateZipSource "first\tunnel-client.exe"), "first")
    [IO.File]::WriteAllText((Join-Path $duplicateZipSource "second\tunnel-client.exe"), "second")
    $duplicateZipPath = Join-Path $temporaryRoot "duplicate-tunnel.zip"
    [System.IO.Compression.ZipFile]::CreateFromDirectory($duplicateZipSource, $duplicateZipPath)
    $duplicateZipEntryRejected = $false
    try { Get-ZipEntrySha256 -ArchivePath $duplicateZipPath -EntryName "tunnel-client.exe" | Out-Null }
    catch { $duplicateZipEntryRejected = $true }
    Assert-True $duplicateZipEntryRejected "Une archive avec plusieurs tunnel-client.exe a été acceptée."

    $portableFixture = Join-Path $temporaryRoot "portable-runtime"
    New-Item -ItemType Directory -Path (Join-Path $portableFixture "profiles"), (Join-Path $portableFixture "state"), (Join-Path $portableFixture "temp"), (Join-Path $portableFixture "npm-cache") -Force | Out-Null
    $tunnelEnvironmentNames = @("TUNNEL_CLIENT_CONFIG", "TUNNEL_CLIENT_PROFILE", "TUNNEL_CLIENT_PROFILE_FILE", "TUNNEL_CLIENT_PROFILE_DIR", "TUNNEL_CLIENT_STATE_DIR")
    $originalTunnelEnvironment = @{}
    foreach ($name in $tunnelEnvironmentNames) {
        if (Test-Path -LiteralPath ("Env:" + $name)) { $originalTunnelEnvironment[$name] = (Get-Item -LiteralPath ("Env:" + $name)).Value }
    }
    $originalTunnelClientConfig = $env:TUNNEL_CLIENT_CONFIG
    $env:TUNNEL_CLIENT_CONFIG = "C:\untrusted\config.yaml"
    $env:TUNNEL_CLIENT_PROFILE = "untrusted-profile"
    $env:TUNNEL_CLIENT_PROFILE_FILE = "C:\untrusted\profile.yaml"
    $env:TUNNEL_CLIENT_PROFILE_DIR = "C:\untrusted\profiles"
    $env:TUNNEL_CLIENT_STATE_DIR = "C:\untrusted\state"
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $portableFixture
    Assert-True ($env:TUNNEL_CLIENT_PROFILE_DIR -eq "C:\untrusted\profiles") "Le répertoire de profils tunnel choisi par l'utilisateur a été modifié."
    Assert-True ($env:TUNNEL_CLIENT_STATE_DIR -eq "C:\untrusted\state") "Le répertoire d'état tunnel choisi par l'utilisateur a été modifié."
    Remove-Item Env:TUNNEL_CLIENT_PROFILE_DIR, Env:TUNNEL_CLIENT_STATE_DIR -ErrorAction SilentlyContinue
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $portableFixture
    Assert-True ($env:TUNNEL_CLIENT_PROFILE_DIR -eq (Join-Path $portableFixture "profiles")) "Le répertoire de profils local par défaut est incorrect."
    Assert-True ($env:TUNNEL_CLIENT_STATE_DIR -eq (Join-Path $portableFixture "state")) "Le répertoire d'état local par défaut est incorrect."
    Assert-True (Test-Path -LiteralPath (Join-Path $portableFixture "profiles") -PathType Container) "Le dossier de profils par défaut n'a pas été créé."
    Assert-True (Test-Path -LiteralPath (Join-Path $portableFixture "state") -PathType Container) "Le dossier d'état par défaut n'a pas été créé."
    Assert-True ($env:TUNNEL_CLIENT_CONFIG -eq "C:\untrusted\config.yaml") "La configuration tunnel utilisateur a été modifiée."
    Assert-True ($env:TUNNEL_CLIENT_PROFILE -eq "untrusted-profile") "Le profil tunnel utilisateur a été modifié."
    Assert-True ($env:TUNNEL_CLIENT_PROFILE_FILE -eq "C:\untrusted\profile.yaml") "Le fichier de profil tunnel utilisateur a été modifié."

    $originalTemp = $env:TEMP
    $originalTmp = $env:TMP

    foreach ($name in $tunnelEnvironmentNames) {
        if ($originalTunnelEnvironment.ContainsKey($name)) {
            Set-Item -Path ("Env:" + $name) -Value $originalTunnelEnvironment[$name]
        }
        else {
            Remove-Item -LiteralPath ("Env:" + $name) -ErrorAction SilentlyContinue
        }
    }

    $fakeNpmPath = Join-Path $temporaryRoot "npm.cmd"
    $npmConfigPath = Join-Path $portableFixture "npmrc"
    $nodeOptionsLog = Join-Path $temporaryRoot "node-options.txt"
    $npmConfigLog = Join-Path $temporaryRoot "npm-config.txt"
    $nodeTlsLog = Join-Path $temporaryRoot "node-tls.txt"
    $sslCertLog = Join-Path $temporaryRoot "ssl-cert.txt"
    $lineBreak = [string][char]13 + [char]10
    [IO.File]::WriteAllText($npmConfigPath, "registry=https://registry.npmjs.org/")
    $fakeNpmContent = "@echo off" + $lineBreak +
        "set NODE_OPTIONS>" + '"' + $nodeOptionsLog + '"' + $lineBreak +
        "set NPM_CONFIG_USERCONFIG>" + '"' + $npmConfigLog + '"' + $lineBreak +
        "if defined NODE_TLS_REJECT_UNAUTHORIZED (echo NODE_TLS_REJECT_UNAUTHORIZED=%NODE_TLS_REJECT_UNAUTHORIZED%) else (echo NODE_TLS_REJECT_UNAUTHORIZED=)>" + '"' + $nodeTlsLog + '"' + $lineBreak +
        "set SSL_CERT_FILE>" + '"' + $sslCertLog + '"' + $lineBreak +
        "exit /b 0" + $lineBreak
    [IO.File]::WriteAllText($fakeNpmPath, $fakeNpmContent, [Text.Encoding]::ASCII)
    $originalNodeOptions = $env:NODE_OPTIONS
    $originalNpmUserConfig = $env:NPM_CONFIG_USERCONFIG
    $originalSslCertFile = $env:SSL_CERT_FILE
    $originalNodeTls = $env:NODE_TLS_REJECT_UNAUTHORIZED
    $env:NODE_OPTIONS = "--require C:\untrusted.js"
    $env:NPM_CONFIG_USERCONFIG = "C:\untrusted\npmrc"
    $env:SSL_CERT_FILE = "C:\untrusted\cert.pem"
    Install-NodeDependency -NpmCommandPath $fakeNpmPath -NpmConfigPath $npmConfigPath -NpmCachePath (Join-Path $portableFixture "npm-cache")
    $nodeOptionsEnvironment = Get-Content -LiteralPath $nodeOptionsLog
    $npmConfigEnvironment = Get-Content -LiteralPath $npmConfigLog
    $nodeTlsEnvironment = Get-Content -LiteralPath $nodeTlsLog
    $sslCertEnvironment = Get-Content -LiteralPath $sslCertLog
    Assert-True ($nodeOptionsEnvironment -match "--require") "npm n'a pas conservé NODE_OPTIONS de l'utilisateur."
    Assert-True ($npmConfigEnvironment -eq "NPM_CONFIG_USERCONFIG=$npmConfigPath") "npm n'a pas utilisé le fichier de configuration contrôlé."
    Assert-True ($nodeTlsEnvironment -eq ("NODE_TLS_REJECT_UNAUTHORIZED=" + [string]$originalNodeTls)) "La variable TLS Node.js de l'utilisateur a été modifiée."
    Assert-True ($sslCertEnvironment -eq "SSL_CERT_FILE=C:\untrusted\cert.pem") "npm n'a pas conservé SSL_CERT_FILE de l'utilisateur."
    Assert-True ($env:NODE_OPTIONS -eq "--require C:\untrusted.js") "Install-NodeDependency n'a pas restauré NODE_OPTIONS."
    Assert-True ($env:NPM_CONFIG_USERCONFIG -eq "C:\untrusted\npmrc") "Install-NodeDependency n'a pas restauré NPM_CONFIG_USERCONFIG."
    Assert-True ($env:SSL_CERT_FILE -eq "C:\untrusted\cert.pem") "Install-NodeDependency n'a pas restauré SSL_CERT_FILE."
    Assert-True ($env:TEMP -eq $originalTemp -and $env:TMP -eq $originalTmp) "npm a modifié TEMP/TMP."
    if ($null -eq $originalSslCertFile) { Remove-Item Env:SSL_CERT_FILE -ErrorAction SilentlyContinue } else { $env:SSL_CERT_FILE = $originalSslCertFile }
    if ($null -eq $originalNodeTls) { Remove-Item Env:NODE_TLS_REJECT_UNAUTHORIZED -ErrorAction SilentlyContinue } else { $env:NODE_TLS_REJECT_UNAUTHORIZED = $originalNodeTls }
    if ($null -eq $originalTunnelClientConfig) { Remove-Item Env:TUNNEL_CLIENT_CONFIG -ErrorAction SilentlyContinue } else { $env:TUNNEL_CLIENT_CONFIG = $originalTunnelClientConfig }
    if ($null -eq $originalNodeOptions) { Remove-Item Env:NODE_OPTIONS -ErrorAction SilentlyContinue } else { $env:NODE_OPTIONS = $originalNodeOptions }
    if ($null -eq $originalNpmUserConfig) { Remove-Item Env:NPM_CONFIG_USERCONFIG -ErrorAction SilentlyContinue } else { $env:NPM_CONFIG_USERCONFIG = $originalNpmUserConfig }

    [IO.File]::WriteAllText($fakeNpmPath, ("@echo off" + $lineBreak + "exit /b 23" + $lineBreak), [Text.Encoding]::ASCII)
    $npmFailureRejected = $false
    try { Install-NodeDependency -NpmCommandPath $fakeNpmPath -NpmConfigPath $npmConfigPath -NpmCachePath (Join-Path $portableFixture "npm-cache") }
    catch { $npmFailureRejected = $true }
    Assert-True $npmFailureRejected "Un échec de npm.cmd a été ignoré."
    $npmPowerShellRejected = $false
    try { Install-NodeDependency -NpmCommandPath (Join-Path $temporaryRoot "npm.ps1") -NpmConfigPath $npmConfigPath -NpmCachePath (Join-Path $portableFixture "npm-cache") }
    catch { $npmPowerShellRejected = $true }
    Assert-True $npmPowerShellRejected "Setup a accepté le lanceur npm.ps1 qui peut terminer son processus PowerShell."
    $identifierKeys = @(
        (ConvertTo-KeyInfo ([ConsoleKey]::T) 't'),
        (ConvertTo-KeyInfo ([ConsoleKey]::U) 'u'),
        (ConvertTo-KeyInfo ([ConsoleKey]::N) 'n'),
        (ConvertTo-KeyInfo ([ConsoleKey]::N) 'n'),
        (ConvertTo-KeyInfo ([ConsoleKey]::E) 'e'),
        (ConvertTo-KeyInfo ([ConsoleKey]::L) 'l'),
        (ConvertTo-KeyInfo ([ConsoleKey]::OemMinus) '_'),
        (ConvertTo-KeyInfo ([ConsoleKey]::D1) '1'),
        (ConvertTo-KeyInfo ([ConsoleKey]::Backspace)),
        (ConvertTo-KeyInfo ([ConsoleKey]::D2) '2'),
        (ConvertTo-KeyInfo ([ConsoleKey]::Enter))
    )
    $identifierState = [pscustomobject]@{ Keys = $identifierKeys; Index = 0 }
    $identifierOutput = [Text.StringBuilder]::new()
    $identifierReader = { $item = $identifierState.Keys[$identifierState.Index]; $identifierState.Index++; return $item }
    $identifierWriter = { param([string]$Text) [void]$identifierOutput.Append($Text) }
    $tunnelId = Read-MaskedInput -Prompt "Tunnel" -ReadKey $identifierReader -WriteText $identifierWriter
    Assert-True ($tunnelId -eq "tunnel_2") "La saisie masquée de l'identifiant ou le retour arrière est incorrect."
    Assert-True ($identifierOutput.ToString().Contains("*")) "L'identifiant n'a pas affiché d'astérisques."
    Assert-True ($identifierOutput.ToString().Contains("`b `b")) "Le retour arrière n'a pas effacé le masque visuel."

    $runtimeText = "runtime-secret"
    $runtimeKeys = @()
    foreach ($character in $runtimeText.Substring(0, $runtimeText.Length - 1).ToCharArray()) {
        $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::A) $character)
    }
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::X) 'x')
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::Backspace))
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::T) $runtimeText[$runtimeText.Length - 1])
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::Enter))
    $runtimeState = [pscustomobject]@{ Keys = $runtimeKeys; Index = 0 }
    $runtimeOutput = [Text.StringBuilder]::new()
    $runtimeReader = { $item = $runtimeState.Keys[$runtimeState.Index]; $runtimeState.Index++; return $item }
    $runtimeWriter = { param([string]$Text) [void]$runtimeOutput.Append($Text) }
    $secureKey = Read-MaskedInput -Prompt "Runtime" -AsSecureString -ReadKey $runtimeReader -WriteText $runtimeWriter
    Assert-True ($secureKey -is [Security.SecureString]) "La clé runtime n'est pas conservée en SecureString."
    Assert-True ((Convert-SecureStringToPlainText $secureKey) -ceq $runtimeText) "La saisie runtime a altéré la clé."
    Assert-True ($runtimeOutput.ToString().Contains("*")) "La clé runtime n'a pas affiché d'astérisques."
    Assert-True ($runtimeOutput.ToString().Contains("`b `b")) "Le retour arrière de la clé runtime n'a pas effacé le masque visuel."
    Assert-True (-not $runtimeOutput.ToString().Contains($runtimeText)) "La clé runtime a été affichée en clair."

    $runtimeLockPath = Join-Path $temporaryRoot "runtime.lock"
    $runtimeLock = Enter-PowerShellMcpRuntimeLock -Path $runtimeLockPath
    try {
        $duplicateLockRejected = $false
        try {
            $duplicateLock = Enter-PowerShellMcpRuntimeLock -Path $runtimeLockPath
            Exit-PowerShellMcpRuntimeLock -Lock $duplicateLock
        }
        catch {
            $duplicateLockRejected = $_.Exception.Message -match "Une autre installation ou instance de tunnel peut déjà être active"
        }
        Assert-True $duplicateLockRejected "Une deuxième instance a pu acquérir le verrou d'exécution."
    }
    finally {
        Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
    }
    $releasedLock = Enter-PowerShellMcpRuntimeLock -Path $runtimeLockPath
    Exit-PowerShellMcpRuntimeLock -Lock $releasedLock

    $processToStop = Start-Process -FilePath $powerShellExecutable -ArgumentList @("-NoProfile", "-Command", "Start-Sleep -Seconds 30") -WindowStyle Hidden -PassThru
    Stop-PowerShellMcpProcessTree -ProcessId $processToStop.Id
    Assert-True ($processToStop.WaitForExit(5000)) "Le processus de test n'a pas été arrêté avec son arbre."
    Assert-True $processToStop.HasExited "Le processus de test est toujours actif après la terminaison."
    $processToStop.Dispose()

    $secretPath = Join-Path $temporaryRoot "runtime.dpapi"
    Protect-LocalSecret -SecureValue $secureKey -Path $secretPath
    $encryptedContent = [IO.File]::ReadAllText($secretPath)
    Assert-True (-not $encryptedContent.Contains($runtimeText)) "Le fichier DPAPI contient la clé en clair."
    Assert-True ((Unprotect-LocalSecret -Path $secretPath) -ceq $runtimeText) "Le test DPAPI aller-retour a échoué."
    [IO.File]::WriteAllText($secretPath, "invalid-base64")
    $corruptSecretRejected = $false
    try { Unprotect-LocalSecret -Path $secretPath | Out-Null }
    catch { $corruptSecretRejected = $true }
    Assert-True $corruptSecretRejected "Un fichier DPAPI corrompu a été accepté."

    $archiveSource = Join-Path $temporaryRoot "archive-source"
    [void](New-Item -ItemType Directory -Path $archiveSource)
    $fixturePath = Join-Path $archiveSource "fixture.txt"
    [IO.File]::WriteAllText($fixturePath, "archive-integrity-fixture")
    $fixtureDigest = Get-FileSha256 -Path $fixturePath
    Assert-True ((Assert-FileSha256 -Path $fixturePath -ExpectedDigest ("sha256:" + $fixtureDigest)) -eq $fixtureDigest) "La vérification SHA-256 valide a échoué."
    $badDigestRejected = $false
    try { Assert-FileSha256 -Path $fixturePath -ExpectedDigest ("sha256:" + ("0" * 64)) | Out-Null }
    catch { $badDigestRejected = $true }
    Assert-True $badDigestRejected "Une archive avec une empreinte incorrecte a été acceptée."

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archivePath = Join-Path $temporaryRoot "fixture.zip"
    $extractPath = Join-Path $temporaryRoot "extracted"
    [IO.Compression.ZipFile]::CreateFromDirectory($archiveSource, $archivePath)
    [IO.Compression.ZipFile]::ExtractToDirectory($archivePath, $extractPath)
    Assert-True ([IO.File]::ReadAllText((Join-Path $extractPath "fixture.txt")) -eq "archive-integrity-fixture") "L'extraction ZIP de test a altéré le contenu."

    $configPath = Join-Path $temporaryRoot "config.json"
    $missingConfigurationRejected = $false
    try { Read-TunnelConfiguration -Path $configPath | Out-Null }
    catch { $missingConfigurationRejected = $true }
    Assert-True $missingConfigurationRejected "Une configuration absente a été acceptée."
    '{"tunnelId":"tunnel_test_123","profile":"powershell-recovery"}' | Set-Content -LiteralPath $configPath -Encoding UTF8
    $configuration = Read-TunnelConfiguration -Path $configPath
    Assert-True ($configuration.tunnelId -eq "tunnel_test_123") "L'identifiant configuré n'a pas été conservé."
    Assert-True ($configuration.profile -eq "powershell-recovery") "Le profil configuré n'a pas été conservé."
    '{"tunnelId":"invalid","profile":"wrong"}' | Set-Content -LiteralPath $configPath -Encoding UTF8
    $invalidConfigurationRejected = $false
    try { Read-TunnelConfiguration -Path $configPath | Out-Null }
    catch { $invalidConfigurationRejected = $true }
    Assert-True $invalidConfigurationRejected "Une configuration invalide a été acceptée."

    $nodePath = (Get-Command node.exe -ErrorAction Stop).Source
    $fakeClientPath = Join-Path $PSScriptRoot "..\fixtures\fake-tunnel-client.mjs"
    $logPath = Join-Path $temporaryRoot "tunnel-arguments.jsonl"
    $env:FAKE_TUNNEL_LOG = $logPath
    $env:CONTROL_PLANE_API_KEY = "ci-only-not-a-real-key"
    $env:CONTROL_PLANE_TUNNEL_ID = "tunnel_test_123"
    $env:FAKE_TUNNEL_EXIT_CODE = "0"

    $mcpCommand = Get-McpCommandLine -NodePath "C:\Program Files\Node\node.exe" -ServerPath "C:\Users\Test User\PowerShell MCP\src\server.mjs"
    Assert-True ($mcpCommand -eq '"C:/Program Files/Node/node.exe" "C:/Users/Test User/PowerShell MCP/src/server.mjs"') "La commande stdio ne normalise pas correctement les chemins avec espaces."
    $initArguments = @(
        $fakeClientPath, "init", "--sample", "sample_mcp_stdio_local",
        "--profile", "powershell-recovery", "--tunnel-id", $env:CONTROL_PLANE_TUNNEL_ID,
        "--mcp-command", $mcpCommand, "--control-plane-api-key-ref", "env:CONTROL_PLANE_API_KEY", "--force"
    )
    $initExitCode = Invoke-TunnelClient -CommandPath $nodePath -Arguments $initArguments
    Assert-True ($initExitCode -eq 0) "La simulation de tunnel-client init a échoué."
    $doctorExitCode = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "doctor", "--profile", "powershell-recovery", "--explain")
    Assert-True ($doctorExitCode -eq 0) "La simulation de tunnel-client doctor a échoué."
    $runExitCode = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "run", "--profile", "powershell-recovery", "--log.level=info", "--log.format=struct-text")
    Assert-True ($runExitCode -eq 0) "La simulation de tunnel-client run a échoué."

    $records = @(Get-Content -LiteralPath $logPath | ForEach-Object { ConvertFrom-Json $_ })
    Assert-True ($records.Count -eq 3) "Le faux client n'a pas reçu les trois commandes attendues."
    Assert-True ($records[0].args[0] -eq "init") "Le premier argument réellement reçu n'est pas init."
    $mcpArgumentIndex = [Array]::IndexOf([string[]]$records[0].args, "--mcp-command")
    $actualMcpCommand = [string]$records[0].args[$mcpArgumentIndex + 1]
    Assert-True ($actualMcpCommand -ceq $mcpCommand) ("Commande MCP altérée. Attendu: " + $mcpCommand + " ; reçu: " + $actualMcpCommand + " ; arguments: " + (ConvertTo-Json -InputObject $records[0].args -Compress))
    Assert-True ($records[0].args -notcontains $env:CONTROL_PLANE_API_KEY) "La clé runtime a été transmise dans les arguments."
    Assert-True ($records[0].hasRuntimeKey) "La variable runtime de test n'a pas été héritée par le client."
    $env:FAKE_TUNNEL_EMIT_LOGS = "1"
    $presentedExitCode = Invoke-TunnelClientWithPresentation -CommandPath $nodePath -Arguments @($fakeClientPath, "run", "--profile", "powershell-recovery") -Component "TUNNEL"
    Assert-True ($presentedExitCode -eq 0) "Le lanceur avec formatage a altéré le code de sortie."
    Remove-Item Env:FAKE_TUNNEL_EMIT_LOGS -ErrorAction Stop

    Assert-True ($records[0].tunnelId -eq "tunnel_test_123") "L'identifiant de tunnel n'a pas été transmis dans l'environnement."

    $env:FAKE_TUNNEL_EXIT_CODE = "17"
    $initFailure = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "init", "--force")
    Assert-True ($initFailure -eq 17) "Le code d'erreur de init a été masqué."
    $env:FAKE_TUNNEL_EXIT_CODE = "23"
    $doctorFailure = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "doctor", "--profile", "powershell-recovery")
    Assert-True ($doctorFailure -eq 23) "Le code d'erreur de doctor a été masqué."
    $env:FAKE_TUNNEL_EXIT_CODE = "31"
    $runFailure = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "run", "--profile", "powershell-recovery")
    Assert-True ($runFailure -eq 31) "Le code d'erreur de run a été masqué."
    $missingClientRejected = $false
    try { Invoke-TunnelClient -CommandPath (Join-Path $temporaryRoot "missing-tunnel-client.exe") -Arguments @("doctor") | Out-Null }
    catch { $missingClientRejected = $true }
    Assert-True $missingClientRejected "Un exécutable tunnel absent n'a pas produit d'erreur."

    $formattedLog = Write-PowerShellMcpLogLine -Line '{"timestamp":"2026-12-05T12:34:56Z","level":"WARN","component":"TEST","message":"Avertissement token=secret-value","duration":"12 ms"}' -DefaultComponent "TEST"
    Assert-True ($formattedLog.Component -eq "TEST" -and $formattedLog.Level -eq "WARN" -and $formattedLog.Message.Contains("Avertissement")) "Le formateur n'a pas rendu les champs du journal."
    Assert-True (-not $formattedLog.Message.Contains("secret-value")) "Le formateur a laissé apparaître une valeur sensible."

    Remove-Item Env:FAKE_TUNNEL_LOG, Env:FAKE_TUNNEL_EXIT_CODE, Env:FAKE_TUNNEL_EMIT_LOGS, Env:CONTROL_PLANE_API_KEY, Env:CONTROL_PLANE_TUNNEL_ID -ErrorAction SilentlyContinue
    Write-Output "Tests d'intégration Windows : saisie masquée, verrou exclusif, terminaison d'arbre, DPAPI, configuration, arguments réels et erreurs tunnel-client validés."
}
finally {
    Remove-Item Env:FAKE_TUNNEL_LOG, Env:FAKE_TUNNEL_EXIT_CODE, Env:FAKE_TUNNEL_EMIT_LOGS, Env:CONTROL_PLANE_API_KEY, Env:CONTROL_PLANE_TUNNEL_ID -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# GitHub Actions propagates the last native-process exit code after a PowerShell script.
# All assertions above throw on failure, so clear stale codes after successful completion.
$global:LASTEXITCODE = 0
