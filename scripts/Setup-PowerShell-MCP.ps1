#requires -Version 5.1
param([switch]$WaitAtEnd, [switch]$LoadFunctionsOnly)
$ErrorActionPreference = "Stop"
$sourceRoot = Split-Path -Parent $PSScriptRoot
$runtimeRoot = $sourceRoot
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

$appRoot = $runtimeRoot
$localRoot = Join-Path $runtimeRoot ".powershell-mcp-data"
$secretDirectory = Join-Path $localRoot "secrets"
$secretPath = Join-Path $secretDirectory "control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryDirectory = Join-Path $runtimeRoot "bin"
$profileName = "powershell-recovery"

function Install-NodeDependency {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$NpmCommandPath, [Parameter(Mandatory)][string]$NodeDirectory, [Parameter(Mandatory)][string]$RuntimeRoot, [Parameter(Mandatory)][string]$NpmConfigPath, [Parameter(Mandatory)][string]$NpmCachePath, [switch]$Portable)
    if ([IO.Path]::GetExtension($NpmCommandPath) -notin @('.cmd', '.exe')) { throw 'Le lanceur npm doit être npm.cmd ou npm.exe.' }
    if (-not (Test-Path -LiteralPath $NpmConfigPath -PathType Leaf)) { throw "La configuration npm est absente : $NpmConfigPath" }
    $names = @("NPM_CONFIG_USERCONFIG", "NPM_CONFIG_GLOBALCONFIG", "NPM_CONFIG_CACHE", "NPM_CONFIG_REGISTRY")
    $original = @{}
    foreach ($name in $names) { if (Test-Path -LiteralPath ("Env:" + $name)) { $original[$name] = (Get-Item -LiteralPath ("Env:" + $name)).Value } }
    try {
        $env:NPM_CONFIG_USERCONFIG = $NpmConfigPath
        $env:NPM_CONFIG_GLOBALCONFIG = $NpmConfigPath
        $env:NPM_CONFIG_CACHE = $NpmCachePath
        $env:NPM_CONFIG_REGISTRY = "https://registry.npmjs.org/"
        & $NpmCommandPath ci --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw "L'installation des dépendances Node.js a échoué avec le code $LASTEXITCODE." }
    }
    finally {
        foreach ($name in $names) {
            Remove-Item -LiteralPath ("Env:" + $name) -ErrorAction SilentlyContinue
            if ($original.ContainsKey($name)) { Set-Item -Path ("Env:" + $name) -Value $original[$name] }
        }
    }
}

function Get-ZipEntrySha256 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArchivePath,
        [Parameter(Mandatory)][string]$EntryName
    )

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $entries = @($archive.Entries | Where-Object { [IO.Path]::GetFileName($_.FullName) -eq $EntryName })
        if ($entries.Count -ne 1) {
            throw "L'archive doit contenir exactement une entrée $EntryName."
        }
        $entryStream = $entries[0].Open()
        $sha256 = [Security.Cryptography.SHA256]::Create()
        try {
            return ([BitConverter]::ToString($sha256.ComputeHash($entryStream))).Replace("-", "").ToLowerInvariant()
        }
        finally {
            $entryStream.Dispose()
            $sha256.Dispose()
        }
    }
    finally {
        $archive.Dispose()
    }
}

function Select-PowerShellExecutable {
    [CmdletBinding()]
    param()

    return Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{})
}

function Protect-PowerShellMcpRuntimeForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    return
}
function Assert-PowerShellMcpRuntimePathForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Le chemin attendu est absent : $Path" }
    return [IO.Path]::GetFullPath($Path)
}
function Assert-PowerShellMcpRuntimeExecutableForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Le fichier attendu est absent : $Path" }
    return [IO.Path]::GetFullPath($Path)
}
function Assert-PowerShellMcpRuntimeTreeForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Le dossier attendu est absent : $Path" }
    return [IO.Path]::GetFullPath($Path)
}
if ($LoadFunctionsOnly) {
    return
}
$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath -ScriptArguments @("-WaitAtEnd")
if ($null -ne $hostExitCode) {
    if ($WaitAtEnd) {
        Write-Information -MessageData "Fin du programme. Appuyez sur une touche pour fermer cette fenêtre..." -InformationAction Continue
        [void][Console]::ReadKey($true)
    }
    exit $hostExitCode
}

$script:portableMode = $true
$runtimeRoot = $sourceRoot
$appRoot = $sourceRoot
$runtimeScripts = $PSScriptRoot
$localRoot = Join-Path $runtimeRoot ".powershell-mcp-data"

$binaryDirectory = Join-Path $runtimeRoot "bin"
$secretDirectory = Join-Path $localRoot "secrets"
$secretPath = Join-Path $secretDirectory "control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
New-Item -ItemType Directory -Force -Path $localRoot, $secretDirectory, $binaryDirectory, (Join-Path $runtimeRoot "profiles"), (Join-Path $runtimeRoot "state"), (Join-Path $runtimeRoot "temp") | Out-Null
New-Item -ItemType Directory -Force -Path $localRoot | Out-Null
$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
    Write-Information -MessageData "=== Installation PowerShell MCP Windows ===" -InformationAction Continue

    $appRoot = $runtimeRoot
    $nodeRuntime = Resolve-PowerShellMcpNodeRuntime -RuntimeRoot $runtimeRoot -Portable
    $nodePath = $nodeRuntime.NodePath
    $npmPath = $nodeRuntime.NpmPath
    $nodeVersion = $nodeRuntime.Version

    $npmConfigPath = Join-Path $appRoot ".npmrc"
    $npmCachePath = Join-Path $appRoot ".npm-cache"
    $npmConfigContent = "registry=https://registry.npmjs.org/" + [Environment]::NewLine + "strict-ssl=true" + [Environment]::NewLine
    [IO.File]::WriteAllText($npmConfigPath, $npmConfigContent, [Text.UTF8Encoding]::new($false))
    Protect-PowerShellMcpRuntimeForMode -Path $appRoot
    Assert-PowerShellMcpRuntimePathForMode -Path $appRoot | Out-Null
    Push-Location $appRoot
    try {
        Install-NodeDependency -NpmCommandPath $npmPath -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot -NpmConfigPath $npmConfigPath -NpmCachePath $npmCachePath -Portable:$script:portableMode
    }
    finally {
        Pop-Location
        Protect-PowerShellMcpRuntimeForMode -Path $appRoot
        Assert-PowerShellMcpRuntimeTreeForMode -Path $appRoot | Out-Null
    }
    Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot -Portable:$script:portableMode
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $runtimeRoot -Portable:$script:portableMode

    New-Item -ItemType Directory -Force -Path $localRoot, $secretDirectory, $binaryDirectory | Out-Null
    Assert-PowerShellMcpRuntimePathForMode -Path $appRoot | Out-Null
    $architecture = $env:PROCESSOR_ARCHITEW6432
    if ([string]::IsNullOrWhiteSpace($architecture)) {
        $architecture = $env:PROCESSOR_ARCHITECTURE
    }
    $assetArchitecture = switch ($architecture.ToUpperInvariant()) {
        "AMD64" { "amd64" }
        "ARM64" { "arm64" }
        default { throw "Architecture Windows non prise en charge : $architecture" }
    }

    $powerShellExecutable = Select-PowerShellExecutable

    $componentManifestPath = Join-Path (Join-Path $runtimeRoot "scripts") "component-versions.json"
    if (-not (Test-Path -LiteralPath $componentManifestPath -PathType Leaf)) {
        throw "Le manifeste de versions est absent du runtime protégé : $componentManifestPath"
    }
    Assert-PowerShellMcpRuntimeExecutableForMode -Path $componentManifestPath | Out-Null
    $componentManifest = Get-Content -LiteralPath $componentManifestPath -Raw | ConvertFrom-Json
    if ($componentManifest.schemaVersion -ne 1 -or $null -eq $componentManifest.tunnelClient) {
        throw "Le schéma du manifeste de versions n'est pas pris en charge."
    }
    $tunnelManifest = $componentManifest.tunnelClient
    if ([string]::IsNullOrWhiteSpace($tunnelManifest.tag) -or $tunnelManifest.tag -notmatch "^v\d+\.\d+\.\d+$" -or $tunnelManifest.version -ne $tunnelManifest.tag.Substring(1)) {
        throw "La version du client tunnel dans le manifeste est invalide ou incohérente."
    }
    $expectedReleaseUrl = "https://github.com/openai/tunnel-client/releases/tag/$($tunnelManifest.tag)"
    if ($tunnelManifest.releaseUrl -ne $expectedReleaseUrl) {
        throw "L'URL de release du client tunnel ne correspond pas au dépôt officiel."
    }
    $asset = $tunnelManifest.assets.$assetArchitecture
    if ($null -eq $asset) {
        throw "Le manifeste ne contient pas d'archive tunnel pour l'architecture $assetArchitecture."
    }
    $assetName = "tunnel-client-$($tunnelManifest.tag)-windows-$assetArchitecture.zip"
    $expectedDownloadUrl = "https://github.com/openai/tunnel-client/releases/download/$($tunnelManifest.tag)/$assetName"
    if ($asset.fileName -ne $assetName -or $asset.url -ne $expectedDownloadUrl) {
        throw "Le nom ou l'URL de l'archive tunnel ne correspond pas à la version et à l'architecture attendues."
    }
    if ([string]::IsNullOrWhiteSpace($asset.sha256) -or $asset.sha256 -notmatch "^[A-Fa-f0-9]{64}$") {
        throw "Le SHA-256 épinglé de l'archive tunnel est absent ou invalide."
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $installationTemporaryRoot = Join-Path (Join-Path $runtimeRoot "temp") ("setup-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $installationTemporaryRoot -Force | Out-Null
    Protect-PowerShellMcpRuntimeForMode -Path $installationTemporaryRoot
    Assert-PowerShellMcpRuntimePathForMode -Path $installationTemporaryRoot | Out-Null
    $downloadPath = Join-Path $installationTemporaryRoot $assetName
    $binaryTemporaryPath = Join-Path $installationTemporaryRoot "tunnel-client.exe.tmp"
    try {
        Invoke-WebRequest -Uri $asset.url -OutFile $downloadPath -UseBasicParsing -TimeoutSec 120
        Protect-PowerShellMcpRuntimeForMode -Path $installationTemporaryRoot
        Assert-PowerShellMcpRuntimePathForMode -Path $installationTemporaryRoot | Out-Null
        Assert-FileSha256 -Path $downloadPath -ExpectedDigest $asset.sha256 | Out-Null
        $expectedBinaryDigest = Get-ZipEntrySha256 -ArchivePath $downloadPath -EntryName "tunnel-client.exe"

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [System.IO.Compression.ZipFile]::OpenRead($downloadPath)
        try {
            $entries = @($archive.Entries | Where-Object { [IO.Path]::GetFileName($_.FullName) -eq "tunnel-client.exe" })
            if ($entries.Count -ne 1) {
                throw "L'archive doit contenir exactement une entrée tunnel-client.exe."
            }
            $entryStream = $entries[0].Open()
            $destinationStream = [IO.File]::Open($binaryTemporaryPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
            try {
                $entryStream.CopyTo($destinationStream)
            }
            finally {
                $destinationStream.Dispose()
                $entryStream.Dispose()
            }
        }
        finally {
            $archive.Dispose()
        }
        Protect-PowerShellMcpRuntimeForMode -Path $installationTemporaryRoot
        Assert-FileSha256 -Path $binaryTemporaryPath -ExpectedDigest $expectedBinaryDigest | Out-Null
        Move-Item -LiteralPath $binaryTemporaryPath -Destination (Join-Path $binaryDirectory "tunnel-client.exe") -Force
        Protect-PowerShellMcpRuntimeForMode -Path $binaryDirectory
        Assert-FileSha256 -Path (Join-Path $binaryDirectory "tunnel-client.exe") -ExpectedDigest $expectedBinaryDigest | Out-Null
        Assert-PowerShellMcpRuntimeExecutableForMode -Path (Join-Path $binaryDirectory "tunnel-client.exe") | Out-Null
    }
    finally {
        if (Test-Path -LiteralPath $installationTemporaryRoot) {
            Remove-Item -LiteralPath $installationTemporaryRoot -Recurse -Force
        }
    }

    try {
        $tunnelId = $env:CONTROL_PLANE_TUNNEL_ID
        if ([string]::IsNullOrWhiteSpace($tunnelId)) {
            $tunnelId = Read-Host -Prompt "Identifiant du tunnel OpenAI dédié à PowerShell MCP : "
        }
        if ($tunnelId -notmatch "^tunnel_[A-Za-z0-9_-]+$") {
            throw "L'identifiant de tunnel ne respecte pas le format attendu tunnel_..."
        }
        $secureKey = Read-MaskedInput -Prompt "Clé runtime OpenAI : " -AsSecureString
        if ($secureKey.Length -eq 0) {
            throw "La clé runtime OpenAI est vide."
        }
        Protect-LocalSecret -SecureValue $secureKey -Path $secretPath
        $config = [ordered]@{
            tunnelId = $tunnelId
            profile = $profileName
            nodeExecutable = $nodePath
            updatedAt = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
        }
        $configTemporaryPath = $configPath + "." + [guid]::NewGuid().ToString("N") + ".tmp"
        try {
            $config | ConvertTo-Json | Set-Content -LiteralPath $configTemporaryPath -Encoding UTF8
            Move-Item -LiteralPath $configTemporaryPath -Destination $configPath -Force
        }
        finally {
            if (Test-Path -LiteralPath $configTemporaryPath -PathType Leaf) {
                Remove-Item -LiteralPath $configTemporaryPath -Force
            }
        }
        $plainPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
        try {
            $env:CONTROL_PLANE_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($plainPointer)
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($plainPointer)
        }
        $env:CONTROL_PLANE_TUNNEL_ID = $tunnelId

        $serverPath = Join-Path $appRoot "src\server.mjs"
        Assert-PowerShellMcpRuntimeExecutableForMode -Path $serverPath | Out-Null
        $mcpCommand = Get-McpCommandLine -NodePath $nodePath -ServerPath $serverPath

        $binaryPath = Join-Path $binaryDirectory "tunnel-client.exe"
        try {
            $initExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("init", "--sample", "sample_mcp_stdio_local", "--profile", $profileName, "--tunnel-id", $tunnelId, "--mcp-command", $mcpCommand, "--control-plane-api-key-ref", "env:CONTROL_PLANE_API_KEY", "--force") -Component "INSTALLATION"
        }
        finally {
            Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "profiles")
            Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "state")
        }
        Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "profiles") | Out-Null
        Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "state") | Out-Null
        if ($initExitCode -ne 0) {
            throw "La création du profil tunnel-client a échoué."
        }

        try {
            $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
        }
        finally {
            Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "profiles")
            Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "state")
        }
        Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "profiles") | Out-Null
        Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "state") | Out-Null
        if ($doctorExitCode -ne 0) {
            throw "Le diagnostic tunnel-client a échoué. Lire les détails ci-dessus avant de relancer Setup.cmd."
        }

        Write-Information -MessageData "" -InformationAction Continue
        Write-Information -MessageData "Installation portable terminée. Lancez Start.cmd depuis : $runtimeRoot" -InformationAction Continue
        Write-Information -MessageData "Dossier d’exécution : $runtimeRoot" -InformationAction Continue
        Write-Information -MessageData "Node.js : $nodeVersion" -InformationAction Continue
        Write-Information -MessageData "Profil : $profileName" -InformationAction Continue
        Write-Information -MessageData "Tunnel : $tunnelId" -InformationAction Continue
        Write-Information -MessageData "Moteur PowerShell détecté : $powerShellExecutable" -InformationAction Continue
        Write-Information -MessageData "Clé runtime : enregistrée chiffrée DPAPI CurrentUser." -InformationAction Continue
    }
    finally {
        if ($null -ne $secureKey) { $secureKey.Dispose() }
    }
}
finally {
    Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
    if ($WaitAtEnd) {
        Write-Information -MessageData "" -InformationAction Continue
        Write-Information -MessageData "Fin du programme. Appuyez sur une touche pour fermer cette fenêtre..." -InformationAction Continue
        [void][Console]::ReadKey($true)
    }
}
