#requires -Version 5.1
param([switch]$WaitAtEnd, [switch]$LoadFunctionsOnly)
$ErrorActionPreference = "Stop"
$programFilesRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
if ([string]::IsNullOrWhiteSpace($programFilesRoot)) {
    throw "Le chemin système Program Files est introuvable ; l'installation protégée ne peut pas continuer."
}
$programFilesRoot = [IO.Path]::GetFullPath($programFilesRoot)
$runtimeRoot = Join-Path $programFilesRoot "PowerShell-MCP-Windows"
$runtimeScripts = Join-Path $runtimeRoot "scripts"
$installedSetupScript = Join-Path $runtimeScripts "Setup-PowerShell-MCP.ps1"
$isInstalledRuntime = [IO.Path]::GetFullPath($PSScriptRoot).Equals([IO.Path]::GetFullPath($runtimeScripts), [StringComparison]::OrdinalIgnoreCase)
if (-not $LoadFunctionsOnly -and (Test-Path -LiteralPath $installedSetupScript -PathType Leaf) -and -not $isInstalledRuntime) {
    throw "Une installation protégée existe déjà. Relancez Setup.cmd pour utiliser son programme de configuration protégé."
}
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

$appRoot = Join-Path $runtimeRoot "app"
$sourceRoot = Split-Path -Parent $PSScriptRoot
if ($isInstalledRuntime) {
    $sourceRoot = $appRoot
}
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretDirectory = Join-Path $localRoot "secrets"
$secretPath = Join-Path $secretDirectory "control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryDirectory = Join-Path $runtimeRoot "bin"
$profileName = "powershell-recovery"

function Install-NodeDependency {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$NpmCommandPath,
        [Parameter(Mandatory)][string]$NodeDirectory,
        [Parameter(Mandatory)][string]$RuntimeRoot,
        [Parameter(Mandatory)][string]$NpmConfigPath,
        [Parameter(Mandatory)][string]$NpmCachePath
    )

    if ([IO.Path]::GetExtension($NpmCommandPath) -notin @('.cmd', '.exe')) {
        throw 'Le lanceur npm doit être npm.cmd ou npm.exe. Le script npm.ps1 ne doit pas être exécuté depuis Setup.'
    }
    if (-not (Test-Path -LiteralPath $NpmConfigPath -PathType Leaf)) {
        throw "La configuration npm protégée est absente : $NpmConfigPath"
    }

    $originalEnvironment = @{}
    foreach ($variable in Get-ChildItem Env:) {
        if ($variable.Name -match "^(NODE_|NPM_CONFIG_)" -or $variable.Name -in @("PATH", "COMSPEC", "PATHEXT", "TEMP", "TMP", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_CA_BUNDLE", "REQUESTS_CA_BUNDLE", "GIT_SSL_CAINFO", "GIT_SSL_NO_VERIFY")) {
            $originalEnvironment[$variable.Name] = $variable.Value
        }
    }

    try {
        Initialize-PowerShellMcpNodeEnvironment -NodeDirectory $NodeDirectory -RuntimeRoot $RuntimeRoot
        $env:NPM_CONFIG_USERCONFIG = $NpmConfigPath
        $env:NPM_CONFIG_GLOBALCONFIG = $NpmConfigPath
        $env:NPM_CONFIG_CACHE = $NpmCachePath
        $env:NPM_CONFIG_REGISTRY = "https://registry.npmjs.org/"
        $env:NPM_CONFIG_STRICT_SSL = "true"
        $env:NPM_CONFIG_AUDIT = "false"
        $env:NPM_CONFIG_FUND = "false"

        & $NpmCommandPath ci --ignore-scripts --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) {
            throw "L'installation des dépendances Node.js a échoué avec le code $LASTEXITCODE."
        }
    }
    finally {
        foreach ($variable in @(Get-ChildItem Env: | Where-Object { $_.Name -match "^(NODE_|NPM_CONFIG_)" -or $_.Name -in @("PATH", "COMSPEC", "PATHEXT", "TEMP", "TMP", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_CA_BUNDLE", "REQUESTS_CA_BUNDLE", "GIT_SSL_CAINFO", "GIT_SSL_NO_VERIFY") })) {
            Remove-Item -LiteralPath ("Env:" + $variable.Name) -ErrorAction Stop
        }
        foreach ($name in $originalEnvironment.Keys) {
            Set-Item -Path ("Env:" + $name) -Value $originalEnvironment[$name] -ErrorAction Stop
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
if ($LoadFunctionsOnly) {
    return
}
if ($isInstalledRuntime) {
    Assert-PowerShellMcpTrustedPath -Path $runtimeRoot -AllowedRoots @($programFilesRoot) | Out-Null
    Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path $PSCommandPath -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path (Join-Path $PSScriptRoot "component-versions.json") -AllowedRoots @($runtimeRoot) | Out-Null
}

$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath -ScriptArguments @("-WaitAtEnd")
if ($null -ne $hostExitCode) {
    if ($WaitAtEnd) {
        Write-Information -MessageData "Fin du programme. Appuyez sur une touche pour fermer cette fenêtre..." -InformationAction Continue
        [void][Console]::ReadKey($true)
    }
    exit $hostExitCode
}

New-Item -ItemType Directory -Force -Path $localRoot | Out-Null
$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
    Write-Information -MessageData "=== Installation PowerShell MCP Windows ===" -InformationAction Continue

    if (-not $isInstalledRuntime) {
        $appRoot = Install-PowerShellMcpRuntime -SourceRoot $sourceRoot -RuntimeRoot $runtimeRoot
    }
    else {
        Assert-PowerShellMcpTrustedPath -Path $runtimeRoot -AllowedRoots @($programFilesRoot) | Out-Null
        Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
        Assert-PowerShellMcpTrustedPath -Path $PSCommandPath -AllowedRoots @($runtimeRoot) | Out-Null
    }

    Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "state")
    Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null
    $nodeRuntime = Resolve-PowerShellMcpNodeRuntime -RuntimeRoot $runtimeRoot
    $nodePath = $nodeRuntime.NodePath
    $npmPath = $nodeRuntime.NpmPath
    $nodeVersion = $nodeRuntime.Version

    $npmConfigPath = Join-Path $appRoot ".npmrc"
    $npmCachePath = Join-Path $appRoot ".npm-cache"
    $npmConfigContent = "registry=https://registry.npmjs.org/" + [Environment]::NewLine + "strict-ssl=true" + [Environment]::NewLine
    [IO.File]::WriteAllText($npmConfigPath, $npmConfigContent, [Text.UTF8Encoding]::new($false))
    Protect-PowerShellMcpRuntime -Path $appRoot
    Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
    Push-Location $appRoot
    try {
        Install-NodeDependency -NpmCommandPath $npmPath -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot -NpmConfigPath $npmConfigPath -NpmCachePath $npmCachePath
    }
    finally {
        Pop-Location
        Protect-PowerShellMcpRuntime -Path $appRoot
        Assert-PowerShellMcpTrustedTree -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
    }
    Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $runtimeRoot

    New-Item -ItemType Directory -Force -Path $localRoot, $secretDirectory, $binaryDirectory | Out-Null
    Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path $nodePath -AllowedRoots (Get-PowerShellMcpProgramFilesRoots) | Out-Null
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
    Assert-PowerShellMcpTrustedExecutable -Path $powerShellExecutable -AllowedRoots ((Get-PowerShellMcpProgramFilesRoots) + @((Get-PowerShellMcpWindowsRoot))) | Out-Null

    $componentManifestPath = Join-Path (Join-Path $runtimeRoot "scripts") "component-versions.json"
    if (-not (Test-Path -LiteralPath $componentManifestPath -PathType Leaf)) {
        throw "Le manifeste de versions est absent du runtime protégé : $componentManifestPath"
    }
    Assert-PowerShellMcpTrustedExecutable -Path $componentManifestPath -AllowedRoots @($runtimeRoot) | Out-Null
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
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $installationTemporaryRoot = Join-Path (Join-Path $runtimeRoot "temp") ("setup-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $installationTemporaryRoot -Force | Out-Null
    Protect-PowerShellMcpRuntime -Path $installationTemporaryRoot
    Assert-PowerShellMcpTrustedPath -Path $installationTemporaryRoot -AllowedRoots @($runtimeRoot) | Out-Null
    $downloadPath = Join-Path $installationTemporaryRoot $assetName
    $binaryTemporaryPath = Join-Path $installationTemporaryRoot "tunnel-client.exe.tmp"
    try {
        Invoke-WebRequest -Uri $asset.url -OutFile $downloadPath -UseBasicParsing
        Protect-PowerShellMcpRuntime -Path $installationTemporaryRoot
        Assert-PowerShellMcpTrustedPath -Path $installationTemporaryRoot -AllowedRoots @($runtimeRoot) | Out-Null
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
        Protect-PowerShellMcpRuntime -Path $installationTemporaryRoot
        Assert-FileSha256 -Path $binaryTemporaryPath -ExpectedDigest $expectedBinaryDigest | Out-Null
        Move-Item -LiteralPath $binaryTemporaryPath -Destination (Join-Path $binaryDirectory "tunnel-client.exe") -Force
        Protect-PowerShellMcpRuntime -Path $binaryDirectory
        Assert-FileSha256 -Path (Join-Path $binaryDirectory "tunnel-client.exe") -ExpectedDigest $expectedBinaryDigest | Out-Null
        Assert-PowerShellMcpTrustedExecutable -Path (Join-Path $binaryDirectory "tunnel-client.exe") -AllowedRoots @($runtimeRoot) | Out-Null
    }
    finally {
        if (Test-Path -LiteralPath $installationTemporaryRoot) {
            Remove-Item -LiteralPath $installationTemporaryRoot -Recurse -Force
        }
    }

    $tunnelId = $env:CONTROL_PLANE_TUNNEL_ID
    if ([string]::IsNullOrWhiteSpace($tunnelId)) {
        $tunnelId = Read-Host -Prompt "Identifiant du tunnel OpenAI dédié à PowerShell MCP : "
    }
    if ($tunnelId -notmatch "^tunnel_[A-Za-z0-9_-]+$") {
        throw "L'identifiant de tunnel ne respecte pas le format attendu tunnel_..."
    }

    $secureKey = Read-MaskedInput -Prompt "Clé runtime OpenAI : " -AsSecureString
    try {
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
        Assert-PowerShellMcpTrustedExecutable -Path $serverPath -AllowedRoots @($runtimeRoot) | Out-Null
        $mcpCommand = Get-McpCommandLine -NodePath $nodePath -ServerPath $serverPath

        $binaryPath = Join-Path $binaryDirectory "tunnel-client.exe"
        try {
            $initExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("init", "--sample", "sample_mcp_stdio_local", "--profile", $profileName, "--tunnel-id", $tunnelId, "--mcp-command", $mcpCommand, "--control-plane-api-key-ref", "env:CONTROL_PLANE_API_KEY", "--force") -Component "INSTALLATION"
        }
        finally {
            Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "profiles")
            Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "state")
        }
        Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "profiles") -AllowedRoots @($runtimeRoot) | Out-Null
        Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null
        if ($initExitCode -ne 0) {
            throw "La création du profil tunnel-client a échoué."
        }

        try {
            $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
        }
        finally {
            Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "profiles")
            Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "state")
        }
        Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "profiles") -AllowedRoots @($runtimeRoot) | Out-Null
        Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null
        if ($doctorExitCode -ne 0) {
            throw "Le diagnostic tunnel-client a échoué. Lire les détails ci-dessus avant de relancer Setup.cmd."
        }

        Write-Information -MessageData "" -InformationAction Continue
        Write-Information -MessageData "Installation terminée dans Program Files. Start.cmd peut être lancé depuis le dépôt ou l'installation protégée." -InformationAction Continue
        Write-Information -MessageData "Runtime protégé : $runtimeRoot" -InformationAction Continue
        Write-Information -MessageData "Node.js : $nodeVersion" -InformationAction Continue
        Write-Information -MessageData "Profil : $profileName" -InformationAction Continue
        Write-Information -MessageData "Tunnel : $tunnelId" -InformationAction Continue
        Write-Information -MessageData "Moteur PowerShell détecté : $powerShellExecutable" -InformationAction Continue
        Write-Information -MessageData "Clé runtime : enregistrée chiffrée DPAPI CurrentUser." -InformationAction Continue
    }
    finally {
        $secureKey.Dispose()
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
