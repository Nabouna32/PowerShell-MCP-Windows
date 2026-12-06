#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RuntimeRoot,
    [Parameter(Mandatory)][string]$AppRoot,
    [Parameter(Mandatory)][string]$NodePath,
    [Parameter(Mandatory)][string]$NpmPath,
    [Parameter(Mandatory)][string]$ModulePath,
    [string]$MinimumVersion,
    [switch]$Portable,
    [switch]$Confirmed,
    [switch]$LoadFunctionsOnly
)
$ErrorActionPreference = "Stop"
Import-Module -Name $ModulePath -Force

function Write-UpdateMessage {
    param([Parameter(Mandatory)][string]$Message)
    Write-Information -MessageData $Message -InformationAction Continue
}

function Get-ReleaseAsset {
    param([Parameter(Mandatory)][object]$Release, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$ExpectedUrl)
    $assets = @($Release.assets | Where-Object { $_.name -ceq $Name })
    if ($assets.Count -ne 1 -or $assets[0].browser_download_url -cne $ExpectedUrl) {
        throw "La Release ne contient pas exactement l'asset officiel attendu : $Name"
    }
    return $assets[0]
}

function Expand-VerifiedReleaseArchive {
    param([string]$ArchivePath, [string]$Destination, [string]$Version)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $prefix = "PowerShell-MCP-Windows-$Version/"
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    $seen = [Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $totalLength = [long]0
    try {
        if ($archive.Entries.Count -lt 10 -or $archive.Entries.Count -gt 5000) { throw "Le nombre d'entrées de l'archive Release est inattendu." }
        foreach ($entry in $archive.Entries) {
            if (-not $entry.FullName.StartsWith($prefix, [StringComparison]::Ordinal)) { throw "L'archive contient un chemin hors du dossier de version attendu." }
            $relativePath = $entry.FullName.Substring($prefix.Length)
            if ([string]::IsNullOrWhiteSpace($relativePath)) { continue }
            $pathSegments = $relativePath.TrimEnd("/") -split "/"
            if ($relativePath.Contains("\") -or $relativePath.Contains(":") -or $relativePath.StartsWith("/") -or $pathSegments -contains "" -or $pathSegments -contains ".." -or $pathSegments -contains ".") { throw "L'archive contient un chemin non sûr." }
            if (-not $seen.Add($relativePath.TrimEnd("/"))) { throw "L'archive contient des chemins en double." }
            $attributeBytes = [BitConverter]::GetBytes([int]$entry.ExternalAttributes)
            $unixType = [BitConverter]::ToUInt16($attributeBytes, 2) -band 0xF000
            if ($unixType -eq 0xA000) { throw "Les liens symboliques ne sont pas acceptés dans l'archive Release." }
            $totalLength += $entry.Length
            if ($entry.Length -gt 100MB -or $totalLength -gt 500MB) { throw "L'archive dépasse les limites de taille autorisées." }
            $destinationPath = [IO.Path]::GetFullPath((Join-Path $Destination ($relativePath.Replace("/", [IO.Path]::DirectorySeparatorChar))))
            $destinationRoot = [IO.Path]::GetFullPath($Destination).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
            if (-not $destinationPath.StartsWith($destinationRoot, [StringComparison]::OrdinalIgnoreCase)) { throw "Une entrée de l'archive sort du dossier d'extraction." }
            if ($entry.FullName.EndsWith("/")) {
                New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
                continue
            }
            New-Item -ItemType Directory -Path (Split-Path -Parent $destinationPath) -Force | Out-Null
            $inputStream = $entry.Open()
            $outputStream = [IO.File]::Open($destinationPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
            try { $inputStream.CopyTo($outputStream) }
            finally { $outputStream.Dispose(); $inputStream.Dispose() }
        }
    }
    finally { $archive.Dispose() }

    $requiredFiles = @(
        "Setup.cmd", "Start.cmd", "package.json", "package-lock.json",
        "scripts/Setup-PowerShell-MCP.ps1", "scripts/Start-PowerShell-MCP.ps1",
        "scripts/PowerShell-MCP-Windows.psm1", "scripts/PowerShell-MCP-Presentation.psm1",
        "scripts/Update-PowerShell-MCP.ps1", "scripts/component-versions.json", "src/server.mjs"
    )
    foreach ($requiredFile in $requiredFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $Destination $requiredFile) -PathType Leaf)) { throw "Un fichier requis est absent de l'archive Release : $requiredFile" }
    }
    $metadata = Get-Content -LiteralPath (Join-Path $Destination "package.json") -Raw | ConvertFrom-Json
    $lockContent = Get-Content -LiteralPath (Join-Path $Destination "package-lock.json") -Raw
    $lockVersionMatch = [regex]::Match($lockContent, '(?s)^\s*\{\s*"name"\s*:\s*"[^"]+"\s*,\s*"version"\s*:\s*"(?<version>[^"]+)"')
    if ($metadata.version -cne $Version -or -not $lockVersionMatch.Success -or $lockVersionMatch.Groups["version"].Value -cne $Version) { throw "Les versions du paquet et du verrou npm ne correspondent pas au tag de la Release." }
}

function Get-ZipEntrySha256 {
    param([string]$ArchivePath)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $entries = @($archive.Entries | Where-Object { [IO.Path]::GetFileName($_.FullName) -ceq "tunnel-client.exe" })
        if ($entries.Count -ne 1) { throw "L'archive tunnel doit contenir exactement une entrée tunnel-client.exe." }
        if ($entries[0].Length -le 0 -or $entries[0].Length -gt 200MB) { throw "Le binaire tunnel dépasse la taille maximale autorisée." }
        $stream = $entries[0].Open()
        $algorithm = [Security.Cryptography.SHA256]::Create()
        try { return ([BitConverter]::ToString($algorithm.ComputeHash($stream))).Replace("-", "").ToLowerInvariant() }
        finally { $algorithm.Dispose(); $stream.Dispose() }
    }
    finally { $archive.Dispose() }
}

function Get-TunnelClientUpdateBinary {
    param([string]$ExtractedRoot, [string]$StageRoot)
    $manifestPath = Join-Path $ExtractedRoot "scripts/component-versions.json"
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1 -or $null -eq $manifest.tunnelClient) { throw "Le manifeste tunnel de la Release est invalide." }
    $tunnel = $manifest.tunnelClient
    if ($tunnel.tag -notmatch "^v\d+\.\d+\.\d+$" -or $tunnel.version -cne $tunnel.tag.Substring(1)) { throw "La version tunnel du manifeste est invalide." }
    $releaseUrl = "https://github.com/openai/tunnel-client/releases/tag/$($tunnel.tag)"
    if ($tunnel.releaseUrl -cne $releaseUrl) { throw "L'URL de release tunnel ne pointe pas vers le dépôt officiel." }
    $architecture = $env:PROCESSOR_ARCHITEW6432
    if ([string]::IsNullOrWhiteSpace($architecture)) { $architecture = $env:PROCESSOR_ARCHITECTURE }
    $assetArchitecture = switch ($architecture.ToUpperInvariant()) {
        "AMD64" { "amd64" }
        "ARM64" { "arm64" }
        default { throw "Architecture Windows non prise en charge pour tunnel-client : $architecture" }
    }
    $asset = $tunnel.assets.$assetArchitecture
    $assetName = "tunnel-client-$($tunnel.tag)-windows-$assetArchitecture.zip"
    $assetUrl = "https://github.com/openai/tunnel-client/releases/download/$($tunnel.tag)/$assetName"
    if ($null -eq $asset -or $asset.fileName -cne $assetName -or $asset.url -cne $assetUrl -or $asset.sha256 -notmatch "^[A-Fa-f0-9]{64}$") {
        throw "L'asset tunnel $assetArchitecture du manifeste est absent ou invalide."
    }
    $downloadPath = Join-Path $StageRoot $assetName
    Invoke-WebRequest -Uri $assetUrl -OutFile $downloadPath -UseBasicParsing -TimeoutSec 120
    if ((Get-Item -LiteralPath $downloadPath).Length -gt 100MB) { throw "L'archive tunnel dépasse la taille maximale autorisée." }
    Assert-FileSha256 -Path $downloadPath -ExpectedDigest $asset.sha256 | Out-Null
    $binaryDigest = Get-ZipEntrySha256 -ArchivePath $downloadPath
    $archive = [System.IO.Compression.ZipFile]::OpenRead($downloadPath)
    try {
        $entry = @($archive.Entries | Where-Object { [IO.Path]::GetFileName($_.FullName) -ceq "tunnel-client.exe" })[0]
        $entryStream = $entry.Open()
        $binaryPath = Join-Path $StageRoot "tunnel-client.exe"
        $outputStream = [IO.File]::Open($binaryPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $entryStream.CopyTo($outputStream) }
        finally { $outputStream.Dispose(); $entryStream.Dispose() }
    }
    finally { $archive.Dispose() }
    Assert-FileSha256 -Path $binaryPath -ExpectedDigest $binaryDigest | Out-Null
    return $binaryPath
}

function Install-VerifiedRelease {
    param([string]$ExtractedRoot, [string]$StageRoot, [string]$Version)
    $stageApp = Join-Path $StageRoot "application"
    if (-not $Portable) {
        New-Item -ItemType Directory -Path $stageApp -Force | Out-Null
        foreach ($fileName in @("package.json", "package-lock.json")) { Copy-Item -LiteralPath (Join-Path $ExtractedRoot $fileName) -Destination $stageApp }
        Copy-Item -LiteralPath (Join-Path $ExtractedRoot "src") -Destination $stageApp -Recurse
    }
    else { $stageApp = $ExtractedRoot }

    Assert-PowerShellMcpTrustedExecutable -Path $NodePath -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path $NpmPath -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection) | Out-Null
    $npmConfigPath = Join-Path $stageApp ".npmrc"
    $npmCachePath = Join-Path $stageApp ".npm-cache"
    [IO.File]::WriteAllText($npmConfigPath, ("registry=https://registry.npmjs.org/" + [Environment]::NewLine + "strict-ssl=true" + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
    New-Item -ItemType Directory -Path $npmCachePath -Force | Out-Null
    $originalEnvironment = @{}
    $environmentNames = @("PATH", "COMSPEC", "PATHEXT", "TEMP", "TMP", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_CA_BUNDLE", "REQUESTS_CA_BUNDLE", "GIT_SSL_CAINFO", "GIT_SSL_NO_VERIFY")
    foreach ($variable in Get-ChildItem Env:) {
        if ($variable.Name -match "^(NODE_|NPM_CONFIG_)" -or $variable.Name -in $environmentNames) {
            $originalEnvironment[$variable.Name] = $variable.Value
        }
    }
    try {
        Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $NodePath) -RuntimeRoot $RuntimeRoot -Portable:$Portable
        $env:NPM_CONFIG_USERCONFIG = $npmConfigPath
        $env:NPM_CONFIG_GLOBALCONFIG = $npmConfigPath
        $env:NPM_CONFIG_CACHE = $npmCachePath
        $env:NPM_CONFIG_REGISTRY = "https://registry.npmjs.org/"
        $env:NPM_CONFIG_STRICT_SSL = "true"
        $env:NPM_CONFIG_AUDIT = "false"
        $env:NPM_CONFIG_FUND = "false"
        Push-Location $stageApp
        try {
            & $NpmPath ci --ignore-scripts --no-audit --no-fund
            if ($LASTEXITCODE -ne 0) { throw "La préparation des dépendances de la nouvelle version a échoué avec le code $LASTEXITCODE." }
        }
        finally { Pop-Location }
    }
    finally {
        foreach ($variable in @(Get-ChildItem Env: | Where-Object { $_.Name -match "^(NODE_|NPM_CONFIG_)" -or $_.Name -in $environmentNames })) {
            Remove-Item -LiteralPath ("Env:" + $variable.Name) -ErrorAction Stop
        }
        foreach ($name in $originalEnvironment.Keys) {
            Set-Item -Path ("Env:" + $name) -Value $originalEnvironment[$name] -ErrorAction Stop
        }
    }

    $tunnelBinaryStagePath = Get-TunnelClientUpdateBinary -ExtractedRoot $ExtractedRoot -StageRoot $StageRoot
    $backupRoot = Join-Path $StageRoot "backup"
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    $replacements = [Collections.Generic.List[object]]::new()
    $replacements.Add([pscustomobject]@{ Source = $tunnelBinaryStagePath; Target = (Join-Path $RuntimeRoot "bin/tunnel-client.exe"); Name = "tunnel-client.exe" })
    if ($Portable) {
        foreach ($name in @("scripts", "src", "node_modules")) {
            $replacements.Add([pscustomobject]@{ Source = (Join-Path $ExtractedRoot $name); Target = (Join-Path $RuntimeRoot $name); Name = $name })
        }
        foreach ($name in @("package.json", "package-lock.json", ".npmrc", "Setup.cmd", "Start.cmd")) {
            $replacements.Add([pscustomobject]@{ Source = (Join-Path $ExtractedRoot $name); Target = (Join-Path $RuntimeRoot $name); Name = $name })
        }
    }
    else {
        $replacements.Add([pscustomobject]@{ Source = $stageApp; Target = $AppRoot; Name = "app" })
        $replacements.Add([pscustomobject]@{ Source = (Join-Path $ExtractedRoot "scripts"); Target = (Join-Path $RuntimeRoot "scripts"); Name = "scripts" })
        foreach ($name in @("Setup.cmd", "Start.cmd")) {
            $replacements.Add([pscustomobject]@{ Source = (Join-Path $ExtractedRoot $name); Target = (Join-Path $RuntimeRoot $name); Name = $name })
        }
    }

    $completed = [Collections.Generic.List[object]]::new()
    try {
        foreach ($replacement in $replacements) {
            $backupPath = Join-Path $backupRoot $replacement.Name
            $hadBackup = Test-Path -LiteralPath $replacement.Target
            if ($hadBackup) { Move-Item -LiteralPath $replacement.Target -Destination $backupPath }
            $completed.Add([pscustomobject]@{ Target = $replacement.Target; Backup = $backupPath; HadBackup = $hadBackup })
            Move-Item -LiteralPath $replacement.Source -Destination $replacement.Target
        }
        if ($Portable) {
            $markerPath = Join-Path $RuntimeRoot "portable.json"
            $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json
            if ($marker.mode -ne "portable") { throw "Le marqueur portable a changé pendant la mise à jour." }
            $marker.version = $Version
            $markerTemporaryPath = $markerPath + "." + [guid]::NewGuid().ToString("N") + ".tmp"
            try {
                $marker | ConvertTo-Json | Set-Content -LiteralPath $markerTemporaryPath -Encoding UTF8
                Move-Item -LiteralPath $markerTemporaryPath -Destination $markerPath -Force
            }
            finally {
                if (Test-Path -LiteralPath $markerTemporaryPath -PathType Leaf) { Remove-Item -LiteralPath $markerTemporaryPath -Force }
            }
        }
        else {
            Protect-PowerShellMcpRuntime -Path $RuntimeRoot
            Assert-PowerShellMcpTrustedPath -Path $RuntimeRoot -AllowedRoots @((Get-PowerShellMcpProgramFilesRoot)) | Out-Null
        }
    }
    catch {
        $updateError = $_
        $rollbackErrors = [Collections.Generic.List[string]]::new()
        for ($index = $completed.Count - 1; $index -ge 0; $index--) {
            $item = $completed[$index]
            try {
                if (Test-Path -LiteralPath $item.Target) { Remove-Item -LiteralPath $item.Target -Recurse -Force }
                if ($item.HadBackup -and (Test-Path -LiteralPath $item.Backup)) { Move-Item -LiteralPath $item.Backup -Destination $item.Target }
                if ($item.HadBackup -and -not (Test-Path -LiteralPath $item.Target)) { throw "La cible restaurée est absente : $($item.Target)" }
            }
            catch { $rollbackErrors.Add($_.Exception.Message) }
        }
        if ($rollbackErrors.Count -gt 0) {
            $script:preserveUpdateWorkRoot = $true
            throw "ÉCHEC RETOUR ARRIÈRE : $($rollbackErrors -join ' ; '). Sauvegarde conservée dans $StageRoot. Ne relancez pas le MCP avant vérification du runtime."
        }
        throw "La mise à jour a échoué ; le retour arrière a été vérifié. Détail : $($updateError.Exception.Message)"
    }
}

if ($LoadFunctionsOnly) { return }

Assert-PowerShellMcpTrustedExecutable -Path $NodePath -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection) | Out-Null
Assert-PowerShellMcpTrustedExecutable -Path $NpmPath -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection) | Out-Null
$script:preserveUpdateWorkRoot = $false
$currentPackagePath = Join-Path $AppRoot "package.json"
if (-not (Test-Path -LiteralPath $currentPackagePath -PathType Leaf)) { throw "Le manifeste de version installé est absent : $currentPackagePath" }
$currentMetadata = Get-Content -LiteralPath $currentPackagePath -Raw | ConvertFrom-Json
if ($currentMetadata.version -notmatch "^\d+\.\d+\.\d+$") { throw "La version actuellement installée est invalide." }
$currentVersion = [version]$currentMetadata.version
$temporaryRoot = Join-Path $RuntimeRoot "temp"
if (-not (Test-Path -LiteralPath $temporaryRoot -PathType Container)) { throw "Le dossier temporaire du runtime est absent." }
$updateWorkRoot = Join-Path $temporaryRoot ("update-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $updateWorkRoot -Force | Out-Null
if (-not $Portable) {
    Protect-PowerShellMcpRuntime -Path $updateWorkRoot
    Assert-PowerShellMcpTrustedPath -Path $updateWorkRoot -AllowedRoots @($RuntimeRoot) | Out-Null
}

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $releaseApiUrl = "https://api.github.com/repos/Nabouna32/PowerShell-MCP-Windows/releases/latest"
    try {
        $release = Invoke-RestMethod -Uri $releaseApiUrl -Headers @{ Accept = "application/vnd.github+json"; "X-GitHub-Api-Version" = "2022-11-28" } -UserAgent "PowerShell-MCP-Windows-Updater" -Method Get -TimeoutSec 15
    }
    catch {
        Write-UpdateMessage "Impossible de vérifier les mises à jour GitHub : $($_.Exception.Message)"
        $continueChoice = Read-Host -Prompt "Continuer avec la version actuelle sans vérification ? (O/N)"
        if ($continueChoice -notin @("O", "o", "Oui", "oui")) { exit 1 }
        return
    }

    if ($release.draft -or $release.prerelease -or $release.tag_name -notmatch "^v(?<version>\d+\.\d+\.\d+)$") { throw "La dernière Release officielle ne respecte pas le format de version stable attendu." }
    $latestVersionText = $Matches.version
    $latestVersion = [version]$latestVersionText
    if (-not [string]::IsNullOrWhiteSpace($MinimumVersion)) {
        if ($MinimumVersion -notmatch "^\d+\.\d+\.\d+$" -or $latestVersion -lt [version]$MinimumVersion) {
            throw "La dernière Release officielle est plus ancienne que la version minimale demandée par Setup."
        }
    }
    if ($latestVersion -le $currentVersion) {
        Write-UpdateMessage "Version installée : $($currentMetadata.version). Aucune mise à jour stable disponible."
        return
    }

    Write-UpdateMessage "Une nouvelle version est disponible : $latestVersionText (version installée : $($currentMetadata.version))."
    if (-not $Confirmed) {
        $installChoice = Read-Host -Prompt "Installer cette mise à jour maintenant ? (O/N)"
        if ($installChoice -notin @("O", "o", "Oui", "oui")) {
            Write-UpdateMessage "Mise à jour reportée. La version actuelle sera démarrée."
            return
        }
    }
    else {
        Write-UpdateMessage "La mise à jour a déjà été confirmée dans Setup."
    }

    $archiveName = "PowerShell-MCP-Windows-$latestVersionText.zip"
    $archiveUrl = "https://github.com/Nabouna32/PowerShell-MCP-Windows/releases/download/$($release.tag_name)/$archiveName"
    $checksumUrl = "https://github.com/Nabouna32/PowerShell-MCP-Windows/releases/download/$($release.tag_name)/SHA256SUMS.txt"
    $archiveAsset = Get-ReleaseAsset -Release $release -Name $archiveName -ExpectedUrl $archiveUrl
    $checksumAsset = Get-ReleaseAsset -Release $release -Name "SHA256SUMS.txt" -ExpectedUrl $checksumUrl
    if ($archiveAsset.size -le 0 -or $archiveAsset.size -gt 250MB -or $checksumAsset.size -le 0 -or $checksumAsset.size -gt 1MB) {
        throw "La taille déclarée des assets de la Release dépasse les limites autorisées."
    }

    $checksumPath = Join-Path $updateWorkRoot "SHA256SUMS.txt"
    $archivePath = Join-Path $updateWorkRoot $archiveName
    Invoke-WebRequest -Uri $checksumUrl -OutFile $checksumPath -UseBasicParsing -TimeoutSec 60
    $checksumLines = @(Get-Content -LiteralPath $checksumPath)
    $checksumPattern = "^(?<digest>[A-Fa-f0-9]{64})\s+\*?" + [regex]::Escape($archiveName) + "$"
    if ($checksumLines.Count -ne 1 -or $checksumLines[0] -notmatch $checksumPattern) { throw "Le fichier SHA256SUMS.txt ne correspond pas au nom de l'archive attendue." }
    $expectedDigest = $Matches.digest.ToLowerInvariant()
    Invoke-WebRequest -Uri $archiveUrl -OutFile $archivePath -UseBasicParsing -TimeoutSec 120
    if ((Get-Item -LiteralPath $archivePath).Length -gt 250MB) { throw "L'archive de mise à jour dépasse la taille maximale autorisée." }
    Assert-FileSha256 -Path $archivePath -ExpectedDigest $expectedDigest | Out-Null

    $extractedRoot = Join-Path $updateWorkRoot "extracted"
    New-Item -ItemType Directory -Path $extractedRoot -Force | Out-Null
    Expand-VerifiedReleaseArchive -ArchivePath $archivePath -Destination $extractedRoot -Version $latestVersionText
    Install-VerifiedRelease -ExtractedRoot $extractedRoot -StageRoot $updateWorkRoot -Version $latestVersionText
    Write-UpdateMessage "Mise à jour $latestVersionText installée. Redémarrage du MCP avec les nouveaux fichiers."
    exit 10
}
catch {
    if ($_.Exception.Message.StartsWith("ÉCHEC RETOUR ARRIÈRE :")) { throw }
    Write-UpdateMessage "La mise à jour n'a pas été appliquée : $($_.Exception.Message)"
    $continueChoice = Read-Host -Prompt "Continuer avec la version précédente ? (O/N)"
    if ($continueChoice -in @("O", "o", "Oui", "oui")) {
        Write-UpdateMessage "La version précédente sera utilisée."
        exit 0
    }
    throw
}
finally {
    if (Test-Path -LiteralPath $updateWorkRoot) {
        if ($script:preserveUpdateWorkRoot) {
            Write-UpdateMessage "Sauvegarde conservée pour récupération manuelle : $updateWorkRoot"
        }
        else {
            Remove-Item -LiteralPath $updateWorkRoot -Recurse -Force
        }
    }
}
