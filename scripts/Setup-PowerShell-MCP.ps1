#requires -Version 5.1
param([switch]$WaitAtEnd, [switch]$LoadFunctionsOnly)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force

$repoRoot = Split-Path -Parent $PSScriptRoot
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretDirectory = Join-Path $localRoot "secrets"
$secretPath = Join-Path $secretDirectory "control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryDirectory = Join-Path $localRoot "bin"
$powerShellDirectory = Join-Path $localRoot "powershell"
$profileName = "powershell-recovery"

function Install-PowerShellRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$AssetArchitecture,
        [Parameter(Mandatory)][string]$PowerShellDirectory
    )

    $releaseTag = "v$Version"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $release = Invoke-RestMethod -TimeoutSec 60 -Uri "https://api.github.com/repos/PowerShell/PowerShell/releases/tags/$releaseTag" -Headers @{ "User-Agent" = "PowerShell-MCP-Windows" }
    if ($release.tag_name -ne $releaseTag -or $release.prerelease -or $release.draft) {
        throw "La release PowerShell $releaseTag n'est pas une release stable officielle."
    }

    $assetName = "PowerShell-$Version-win-$AssetArchitecture.zip"
    $asset = @($release.assets | Where-Object { $_.name -eq $assetName })[0]
    $expectedDigests = @{
        "7.0.0" = @{
            "x64" = "sha256:cda2ca2227fbec2c753aa760859667b02007d14646a831bd908b8f749cbcc687"
            "arm64" = "sha256:2fd04091f7aacf2bbba470edc92a28034cd6f54999f7a880404ad17954476abf"
        }
        "7.6.6" = @{
            "x64" = "sha256:02fe458be20493fbdf43f61ea20610b811ee6c738ab1676c61b9cfcd1a33c860"
            "arm64" = "sha256:bbde9dda31d148415eccb5fbe1638e6400a144187b006e5b3fd8ec2f39d781be"
        }
        "7.7.0" = @{
            "x64" = "sha256:7c74e03b20a75b59715847439d046a6214b1863ee79b187872980f139bb4a05f"
            "arm64" = "sha256:5dc7440cd98f0ba786a44d7db9205df5058474fd4db143caf7171e8375f34f75"
        }
    }
    $expectedDigest = $expectedDigests[$Version][$AssetArchitecture]
    if ($null -eq $asset -or [string]::IsNullOrWhiteSpace($expectedDigest) -or (-not [string]::IsNullOrWhiteSpace($asset.digest) -and $asset.digest -ne $expectedDigest)) {
        throw "L'archive officielle $assetName ou son empreinte SHA-256 ne correspond pas à la version épinglée."
    }

    New-Item -ItemType Directory -Force -Path $PowerShellDirectory | Out-Null
    $targetDirectory = Join-Path $PowerShellDirectory $Version
    $targetExecutable = Join-Path $targetDirectory "pwsh.exe"
    if (Test-Path -LiteralPath $targetDirectory) {
        if (-not (Test-Path -LiteralPath $targetExecutable -PathType Leaf)) {
            throw "Le dossier PowerShell $Version existe mais ne contient pas pwsh.exe. Il ne sera pas écrasé."
        }
        Assert-MicrosoftPowerShellExecutable -Path $targetExecutable | Out-Null
        $existingVersion = (& $targetExecutable --version).Trim()
        if ($LASTEXITCODE -ne 0 -or $existingVersion -ne "PowerShell $Version") {
            throw "Le moteur PowerShell déjà présent dans $targetDirectory ne correspond pas à la version attendue."
        }
        return $targetExecutable
    }

    $downloadPath = Join-Path ([IO.Path]::GetTempPath()) ("PowerShell-" + $Version + "-" + [guid]::NewGuid().ToString("N") + ".zip")
    $temporaryDirectory = Join-Path $PowerShellDirectory ($Version + "." + [guid]::NewGuid().ToString("N"))
    try {
        $ProgressPreference = "SilentlyContinue"
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri $asset.browser_download_url -OutFile $downloadPath
        Assert-FileSha256 -Path $downloadPath -ExpectedDigest $expectedDigest | Out-Null
        Expand-Archive -LiteralPath $downloadPath -DestinationPath $temporaryDirectory -Force

        $temporaryExecutable = Join-Path $temporaryDirectory "pwsh.exe"
        if (-not (Test-Path -LiteralPath $temporaryExecutable -PathType Leaf)) {
            throw "pwsh.exe est absent de l'archive PowerShell $Version."
        }
        Assert-MicrosoftPowerShellExecutable -Path $temporaryExecutable | Out-Null
        $downloadedVersion = (& $temporaryExecutable --version).Trim()
        if ($LASTEXITCODE -ne 0 -or $downloadedVersion -ne "PowerShell $Version") {
            throw "La version du moteur extrait ne correspond pas à la release PowerShell $Version."
        }

        Move-Item -LiteralPath $temporaryDirectory -Destination $targetDirectory | Out-Null
    }
    finally {
        foreach ($temporaryPath in @($downloadPath, $temporaryDirectory)) {
            if (Test-Path -LiteralPath $temporaryPath) {
                Remove-Item -LiteralPath $temporaryPath -Recurse -Force
            }
        }
    }

    return $targetExecutable
}

function Get-PowerShellMcpVersionStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$VersionOutput)

    $normalizedOutput = $VersionOutput.Trim()
    if ($normalizedOutput -notmatch "^PowerShell (?<major>\d+)\.(?<minor>\d+)\.(?<patch>\d+)(?<prerelease>-[0-9A-Za-z.-]+)?$") {
        return $null
    }

    $version = [version]::new([int]$Matches.major, [int]$Matches.minor, [int]$Matches.patch)
    $prerelease = $Matches.prerelease
    $minimumVersion = [version]"7.0.0"
    if ($version.Major -ne 7 -or $version -lt $minimumVersion -or ($version -eq $minimumVersion -and -not [string]::IsNullOrWhiteSpace($prerelease))) {
        return $null
    }

    $isTested = $normalizedOutput -in @("PowerShell 7.0.0", "PowerShell 7.6.6", "PowerShell 7.7.0")
    return [pscustomobject]@{
        Version = $normalizedOutput.Substring("PowerShell ".Length)
        CoreVersion = $version
        IsPrerelease = -not [string]::IsNullOrWhiteSpace($prerelease)
        IsTested = $isTested
    }
}

function Select-PowerShellMcpVersion {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Candidates)

    return $Candidates |
        Sort-Object -Property @{ Expression = { $_.VersionStatus.CoreVersion }; Descending = $true }, @{ Expression = { $_.VersionStatus.IsPrerelease }; Descending = $false } |
        Select-Object -First 1
}

function Select-PowerShellExecutable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PowerShellDirectory,
        [Parameter(Mandatory)][string]$AssetArchitecture,
        [string]$CurrentExecutable,
        [scriptblock]$PromptReader
    )

    if ($null -eq $PromptReader) {
        $PromptReader = { param($Prompt) Read-Host $Prompt }
    }

    $windowsPowerShellExecutable = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $candidatePaths = @()
    if (-not [string]::IsNullOrWhiteSpace($CurrentExecutable) -and [IO.Path]::GetFileName($CurrentExecutable) -ieq "pwsh.exe") {
        if (Test-Path -LiteralPath $CurrentExecutable -PathType Leaf) {
            $candidatePaths += [IO.Path]::GetFullPath($CurrentExecutable)
        }
        else {
            Write-Information -MessageData "Le moteur PowerShell précédemment configuré est absent : $CurrentExecutable. Un nouveau choix est nécessaire." -InformationAction Continue
        }
    }

    $pathCommands = @(Get-Command "pwsh.exe" -CommandType Application -All -ErrorAction SilentlyContinue)
    foreach ($pathCommand in $pathCommands) {
        $candidatePaths += [IO.Path]::GetFullPath($pathCommand.Source)
    }
    $candidatePaths = @($candidatePaths | Select-Object -Unique)

    $validCandidates = @()
    foreach ($candidatePath in $candidatePaths) {
        $signature = Get-AuthenticodeSignature -FilePath $candidatePath
        if ($signature.Status -ne "Valid" -or $null -eq $signature.SignerCertificate -or $signature.SignerCertificate.Subject -notlike "*Microsoft Corporation*") {
            Write-Information -MessageData "Le pwsh.exe détecté à $candidatePath n'a pas une signature Microsoft valide. Il ne sera pas exécuté ni sélectionné." -InformationAction Continue
            continue
        }

        $executable = Assert-MicrosoftPowerShellExecutable -Path $candidatePath
        $versionOutput = (& $executable --version).Trim()
        if ($LASTEXITCODE -ne 0) {
            Write-Information -MessageData "Le pwsh.exe détecté à $candidatePath ne répond pas correctement à --version. Il ne sera pas sélectionné." -InformationAction Continue
            continue
        }

        $versionStatus = Get-PowerShellMcpVersionStatus -VersionOutput $versionOutput
        if ($null -eq $versionStatus) {
            Write-Information -MessageData "PowerShell $versionOutput est inférieur au minimum technique 7.0.0 ou sa version est illisible. Il ne sera pas sélectionné." -InformationAction Continue
            continue
        }

        $validCandidates += [pscustomobject]@{
            Source = $candidatePath
            VersionStatus = $versionStatus
        }
    }

    $existingPowerShell = $null
    if ($validCandidates.Count -gt 0) {
        $existingPowerShell = Select-PowerShellMcpVersion -Candidates $validCandidates
    }

    if ($null -ne $existingPowerShell) {
        $existingVersionStatus = $existingPowerShell.VersionStatus
        $existingVersion = $existingVersionStatus.Version
        if ($existingVersionStatus.IsTested) {
            Write-Information -MessageData "PowerShell $existingVersion figure dans la matrice CI et sa signature Microsoft est valide." -InformationAction Continue
        }
        else {
            Write-Information -MessageData "PowerShell $existingVersion respecte le minimum technique 7.0.0, mais n'est pas dans la matrice CI. Son fonctionnement n'est pas garanti par nos tests." -InformationAction Continue
        }
        if ($existingVersionStatus.IsPrerelease) {
            Write-Information -MessageData "Cette installation est une préversion. Elle peut contenir des régressions et n'est pas recommandée pour un usage de production." -InformationAction Continue
        }

        $menu = @([pscustomobject]@{ Number = "1"; Label = "Utiliser PowerShell $existingVersion déjà installé"; Action = "existing" })
        $nextNumber = 2
        if ($existingVersionStatus.CoreVersion -lt [version]"7.6.6") {
            $menu += [pscustomobject]@{ Number = [string]$nextNumber; Label = "Installer PowerShell 7.6.6 LTS"; Action = "lts" }
            $nextNumber++
        }
        if ($existingVersionStatus.CoreVersion -lt [version]"7.7.0" -or ($existingVersionStatus.CoreVersion -eq [version]"7.7.0" -and $existingVersionStatus.IsPrerelease)) {
            $menu += [pscustomobject]@{ Number = [string]$nextNumber; Label = "Installer PowerShell 7.7.0 stable"; Action = "stable" }
            $nextNumber++
        }
        $legacyNumber = [string]$nextNumber
        $menu += [pscustomobject]@{ Number = $legacyNumber; Label = "Ignorer PowerShell 7 et conserver Windows PowerShell 5.1"; Action = "legacy" }

        foreach ($item in $menu) {
            Write-Information -MessageData "[$($item.Number)] $($item.Label)" -InformationAction Continue
        }
        $choice = & $PromptReader "Moteur MCP [1]"
        if ([string]::IsNullOrWhiteSpace($choice)) { $choice = "1" }
        $selectedOption = $menu | Where-Object { $_.Number -eq $choice } | Select-Object -First 1
        if ($null -eq $selectedOption) {
            throw "Choix de moteur invalide. Relancer Setup.cmd et sélectionner une option proposée."
        }
        switch ($selectedOption.Action) {
            "existing" { return [IO.Path]::GetFullPath($existingPowerShell.Source) }
            "lts" { return (Install-PowerShellRuntime -Version "7.6.6" -AssetArchitecture $AssetArchitecture -PowerShellDirectory $PowerShellDirectory) }
            "stable" { return (Install-PowerShellRuntime -Version "7.7.0" -AssetArchitecture $AssetArchitecture -PowerShellDirectory $PowerShellDirectory) }
            "legacy" { return $windowsPowerShellExecutable }
        }
    }

    Write-Information -MessageData "Aucune installation PowerShell 7 compatible n'a été détectée. PowerShell 7 est recommandé, mais reste facultatif : Windows PowerShell 5.1 est également testé." -InformationAction Continue
    Write-Information -MessageData "[1] Installer PowerShell 7.6.6 LTS dans le dossier local du projet" -InformationAction Continue
    Write-Information -MessageData "[2] Installer PowerShell 7.7.0 stable dans le dossier local du projet" -InformationAction Continue
    Write-Information -MessageData "[3] Ignorer et conserver Windows PowerShell 5.1" -InformationAction Continue
    $choice = & $PromptReader "Moteur MCP [3]"
    if ([string]::IsNullOrWhiteSpace($choice)) { $choice = "3" }
    switch ($choice) {
        "1" { return (Install-PowerShellRuntime -Version "7.6.6" -AssetArchitecture $AssetArchitecture -PowerShellDirectory $PowerShellDirectory) }
        "2" { return (Install-PowerShellRuntime -Version "7.7.0" -AssetArchitecture $AssetArchitecture -PowerShellDirectory $PowerShellDirectory) }
        "3" { return $windowsPowerShellExecutable }
        default { throw "Choix de moteur invalide. Relancer Setup.cmd et sélectionner une option proposée." }
    }
}

if ($LoadFunctionsOnly) {
    return
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -WaitAtEnd' -f $PSCommandPath
    $elevatedProcess = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $arguments -WorkingDirectory $repoRoot -Wait -PassThru
    exit $elevatedProcess.ExitCode
}

New-Item -ItemType Directory -Force -Path $localRoot | Out-Null
$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
Write-Information -MessageData "=== Installation PowerShell MCP Windows ===" -InformationAction Continue

$previousPowerShellExecutable = $null
if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    $previousConfiguration = Read-TunnelConfiguration -Path $configPath -ExpectedProfile $profileName
    $previousEngineProperty = $previousConfiguration.PSObject.Properties["powerShellExecutable"]
    if ($null -ne $previousEngineProperty) {
        $previousPowerShellExecutable = [string]$previousEngineProperty.Value
    }
}

$nodeCommand = Get-Command "node.exe" -ErrorAction Stop
$npmCommand = Get-Command "npm" -ErrorAction Stop
$nodeVersion = (& $nodeCommand.Source --version).Trim()
if ([version]($nodeVersion.TrimStart("v")) -lt [version]"22.0") {
    throw "Node.js 22 ou supérieur est requis. Version détectée : $nodeVersion"
}

Push-Location $repoRoot
try {
    & $npmCommand.Source ci --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) {
        throw "L'installation des dépendances Node.js a échoué."
    }
}
finally {
    Pop-Location
}

New-Item -ItemType Directory -Force -Path $localRoot, $secretDirectory, $binaryDirectory, $powerShellDirectory | Out-Null

$architecture = $env:PROCESSOR_ARCHITEW6432
if ([string]::IsNullOrWhiteSpace($architecture)) {
    $architecture = $env:PROCESSOR_ARCHITECTURE
}
$assetArchitecture = switch ($architecture.ToUpperInvariant()) {
    "AMD64" { "amd64" }
    "ARM64" { "arm64" }
    default { throw "Architecture Windows non prise en charge : $architecture" }
}

$powerShellAssetArchitecture = if ($assetArchitecture -eq "amd64") { "x64" } else { "arm64" }
$powerShellExecutable = Select-PowerShellExecutable -PowerShellDirectory $powerShellDirectory -AssetArchitecture $powerShellAssetArchitecture -CurrentExecutable $previousPowerShellExecutable
$powerShellExecutable = Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{ powerShellExecutable = $powerShellExecutable })

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$release = Invoke-RestMethod -Uri "https://api.github.com/repos/openai/tunnel-client/releases/latest" -Headers @{ "User-Agent" = "PowerShell-MCP-Windows" }
$assetName = "tunnel-client-$($release.tag_name)-windows-$assetArchitecture.zip"
$asset = @($release.assets | Where-Object { $_.name -eq $assetName })[0]
if ($null -eq $asset -or [string]::IsNullOrWhiteSpace($asset.digest)) {
    throw "L'archive officielle $assetName ou son empreinte SHA-256 est introuvable."
}

$downloadPath = Join-Path ([IO.Path]::GetTempPath()) $assetName
$extractPath = Join-Path ([IO.Path]::GetTempPath()) ("powershell-mcp-" + [guid]::NewGuid().ToString("N"))
$binaryTemporaryPath = Join-Path $binaryDirectory ("tunnel-client-" + [guid]::NewGuid().ToString("N") + ".tmp")
try {
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $downloadPath -UseBasicParsing
    Assert-FileSha256 -Path $downloadPath -ExpectedDigest $asset.digest | Out-Null

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($downloadPath, $extractPath)
    $binary = Get-ChildItem -LiteralPath $extractPath -Filter "tunnel-client.exe" -File -Recurse | Select-Object -First 1
    if ($null -eq $binary) {
        throw "tunnel-client.exe est absent de l'archive officielle."
    }
    Copy-Item -LiteralPath $binary.FullName -Destination $binaryTemporaryPath
    Move-Item -LiteralPath $binaryTemporaryPath -Destination (Join-Path $binaryDirectory "tunnel-client.exe") -Force
}
finally {
    foreach ($temporaryPath in @($downloadPath, $extractPath, $binaryTemporaryPath)) {
        if (Test-Path -LiteralPath $temporaryPath) {
            Remove-Item -LiteralPath $temporaryPath -Recurse -Force
        }
    }
}

$tunnelId = $env:CONTROL_PLANE_TUNNEL_ID
if ([string]::IsNullOrWhiteSpace($tunnelId)) {
    $tunnelId = Read-MaskedInput -Prompt "Identifiant du NOUVEAU tunnel OpenAI dédié à PowerShell MCP : "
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
        powerShellExecutable = $powerShellExecutable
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

    $serverPath = Join-Path $repoRoot "src\server.mjs"
    $nodePath = $nodeCommand.Source
    $mcpCommand = Get-McpCommandLine -NodePath $nodePath -ServerPath $serverPath

    $binaryPath = Join-Path $binaryDirectory "tunnel-client.exe"
    $initExitCode = Invoke-TunnelClient -CommandPath $binaryPath -Arguments @("init", "--sample", "sample_mcp_stdio_local", "--profile", $profileName, "--tunnel-id", $tunnelId, "--mcp-command", $mcpCommand, "--control-plane-api-key-ref", "env:CONTROL_PLANE_API_KEY", "--force")
    if ($initExitCode -ne 0) {
        throw "La création du profil tunnel-client a échoué."
    }

    $doctorExitCode = Invoke-TunnelClient -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain")
    if ($doctorExitCode -ne 0) {
        throw "Le diagnostic tunnel-client a échoué. Lire les détails ci-dessus avant de relancer Setup.cmd."
    }

    Write-Information -MessageData "" -InformationAction Continue
    Write-Information -MessageData "Installation terminée. Double-cliquer sur Start.cmd pour démarrer le tunnel et le MCP." -InformationAction Continue
    Write-Information -MessageData "Profil : $profileName" -InformationAction Continue
    Write-Information -MessageData "Tunnel : $tunnelId" -InformationAction Continue
    Write-Information -MessageData "Moteur MCP : $powerShellExecutable" -InformationAction Continue
    Write-Information -MessageData "Clé runtime : enregistrée chiffrée DPAPI CurrentUser, jamais écrite en clair sur disque." -InformationAction Continue
}
finally {
    $secureKey.Dispose()
}
}
finally {
    Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
    if ($WaitAtEnd) {
        Write-Information -MessageData "" -InformationAction Continue
        Write-Information -MessageData "Installation terminee. Appuyez sur une touche pour fermer cette fenetre..." -InformationAction Continue
        [void][Console]::ReadKey($true)
    }
}
