#requires -Version 5.1
$ErrorActionPreference = "Stop"
$portableRoot = Split-Path -Parent $PSScriptRoot
$portableMarkerPath = Join-Path $portableRoot "portable.json"
$isPortableRuntime = Test-Path -LiteralPath $portableMarkerPath -PathType Leaf
if ($isPortableRuntime) {
    $portableMarker = Get-Content -LiteralPath $portableMarkerPath -Raw | ConvertFrom-Json
    if ($portableMarker.mode -ne "portable" -or [string]::IsNullOrWhiteSpace([string]$portableMarker.version)) {
        throw "Le marqueur du mode portable est invalide."
    }
    $runtimeRoot = $portableRoot
    $runtimeScripts = Join-Path $runtimeRoot "scripts"
}
else {
    $programFilesRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    if ([string]::IsNullOrWhiteSpace($programFilesRoot)) {
        throw "Le chemin système Program Files est introuvable ; le runtime protégé est indisponible."
    }
    $programFilesRoot = [IO.Path]::GetFullPath($programFilesRoot)
    $runtimeRoot = Join-Path $programFilesRoot "PowerShell-MCP-Windows"
    $runtimeScripts = Join-Path $runtimeRoot "scripts"
    if (-not [IO.Path]::GetFullPath($PSScriptRoot).Equals([IO.Path]::GetFullPath($runtimeScripts), [StringComparison]::OrdinalIgnoreCase)) {
        throw "Le serveur ne peut pas être lancé depuis le dépôt modifiable. Utilisez Start.cmd pour démarrer l'installation protégée ou choisissez le mode portable dans Setup.cmd."
    }
}
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

if ($isPortableRuntime) {
    $appRoot = $runtimeRoot
    $localRoot = Join-Path $runtimeRoot ".powershell-mcp-data"
}
else {
    $appRoot = Join-Path $runtimeRoot "app"
    $localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
}
$secretPath = Join-Path $localRoot "secrets\control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryPath = Join-Path $runtimeRoot "bin\tunnel-client.exe"
$profileName = "powershell-recovery"

function Protect-PowerShellMcpRuntimeForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not $isPortableRuntime) {
        Protect-PowerShellMcpRuntime -Path $Path
    }
}

function Assert-PowerShellMcpRuntimePathForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if ($isPortableRuntime) {
        $fullPath = [IO.Path]::GetFullPath($Path)
        if (-not (Test-Path -LiteralPath $fullPath) -or -not (Test-PowerShellMcpPathWithinRoot -Path $fullPath -AllowedRoots @($runtimeRoot))) {
            throw "Le chemin du runtime portable est absent ou hors du dossier choisi : $fullPath"
        }
        return $fullPath
    }
    if ([IO.Path]::GetFullPath($Path).Equals([IO.Path]::GetFullPath($runtimeRoot), [StringComparison]::OrdinalIgnoreCase)) {
        return Assert-PowerShellMcpTrustedPath -Path $Path -AllowedRoots @($programFilesRoot)
    }
    return Assert-PowerShellMcpTrustedPath -Path $Path -AllowedRoots @($runtimeRoot)
}

function Assert-PowerShellMcpRuntimeExecutableForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if ($isPortableRuntime) {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            throw "Le fichier du runtime portable est absent : $Path"
        }
        return Assert-PowerShellMcpRuntimePathForMode -Path $Path
    }
    return Assert-PowerShellMcpTrustedExecutable -Path $Path -AllowedRoots @($runtimeRoot)
}

function Assert-PowerShellMcpRuntimeTreeForMode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if ($isPortableRuntime) {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
            throw "Le dossier du runtime portable est absent : $Path"
        }
        return Assert-PowerShellMcpRuntimePathForMode -Path $Path
    }
    return Assert-PowerShellMcpTrustedTree -Path $Path -AllowedRoots @($runtimeRoot)
}

if (-not $isPortableRuntime) {
    Assert-PowerShellMcpTrustedPath -Path $runtimeRoot -AllowedRoots @($programFilesRoot) | Out-Null
}
Assert-PowerShellMcpRuntimePathForMode -Path $appRoot | Out-Null
Assert-PowerShellMcpRuntimeExecutableForMode -Path $PSCommandPath | Out-Null
Assert-PowerShellMcpRuntimeExecutableForMode -Path (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") | Out-Null
Assert-PowerShellMcpRuntimeExecutableForMode -Path (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") | Out-Null
Assert-PowerShellMcpRuntimeTreeForMode -Path $appRoot | Out-Null
Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "profiles") | Out-Null
Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "state") | Out-Null

$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath
if ($null -ne $hostExitCode) {
    exit $hostExitCode
}

$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
    Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "state")
    Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "state") | Out-Null
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "La configuration locale est absente. Lancer Setup.cmd."
    }
    if (-not (Test-Path -LiteralPath $secretPath -PathType Leaf)) {
        throw "La clé runtime chiffrée est absente. Lancer Setup.cmd."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $appRoot "node_modules") -PathType Container)) {
        throw "Les dépendances Node.js de l'installation protégée sont absentes. Relancer Setup.cmd."
    }

    Assert-PowerShellMcpRuntimePathForMode -Path $runtimeRoot | Out-Null
    Assert-PowerShellMcpRuntimePathForMode -Path $appRoot | Out-Null
    Assert-PowerShellMcpRuntimePathForMode -Path (Join-Path $appRoot "node_modules") | Out-Null
    Assert-PowerShellMcpRuntimeExecutableForMode -Path $PSCommandPath | Out-Null
    Assert-PowerShellMcpRuntimeExecutableForMode -Path $binaryPath | Out-Null

    $config = Read-TunnelConfiguration -Path $configPath -ExpectedProfile $profileName
    if ([string]::IsNullOrWhiteSpace([string]$config.nodeExecutable)) {
        throw "La configuration ne référence pas un Node.js protégé. Relancer Setup.cmd pour migrer l'installation."
    }
    $nodePath = Assert-PowerShellMcpTrustedExecutable -Path ([string]$config.nodeExecutable) -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection)
    $nodeVersion = (& $nodePath --version).Trim()
    if ($LASTEXITCODE -ne 0 -or $nodeVersion -notmatch "^v(?<version>\d+\.\d+\.\d+)$" -or [version]$Matches.version -lt [version]"22.0.0") {
        throw "Le Node.js configuré n'est pas disponible ou n'est plus compatible : $nodePath"
    }
    $serverPath = Join-Path $appRoot "src\server.mjs"
    Assert-PowerShellMcpRuntimeExecutableForMode -Path $serverPath | Out-Null
    Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot -Portable:$isPortableRuntime
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $runtimeRoot -Portable:$isPortableRuntime

    $powerShellExecutable = Resolve-PowerShellMcpExecutable -Configuration $config
    Assert-PowerShellMcpTrustedExecutable -Path $powerShellExecutable -AllowedRoots ((Get-PowerShellMcpProgramFilesRootCollection) + @((Get-PowerShellMcpWindowsRoot))) | Out-Null
    $npmPath = Join-Path (Split-Path -Parent $nodePath) "npm.cmd"
    Assert-PowerShellMcpTrustedExecutable -Path $npmPath -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection) | Out-Null
    $updateScriptPath = Join-Path $PSScriptRoot "Update-PowerShell-MCP.ps1"
    $updateModulePath = Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1"
    Assert-PowerShellMcpRuntimeExecutableForMode -Path $updateScriptPath | Out-Null
    Assert-PowerShellMcpRuntimeExecutableForMode -Path $updateModulePath | Out-Null
    $updateHelperId = [guid]::NewGuid().ToString("N")
    $updateHelperPath = Join-Path (Join-Path $runtimeRoot "temp") ("update-helper-" + $updateHelperId + ".ps1")
    $updateHelperModulePath = Join-Path (Join-Path $runtimeRoot "temp") ("update-module-" + $updateHelperId + ".psm1")
    $updateApplied = $false
    try {
        Copy-Item -LiteralPath $updateScriptPath -Destination $updateHelperPath
        Copy-Item -LiteralPath $updateModulePath -Destination $updateHelperModulePath
        Assert-PowerShellMcpRuntimeExecutableForMode -Path $updateHelperPath | Out-Null
        Assert-PowerShellMcpRuntimeExecutableForMode -Path $updateHelperModulePath | Out-Null
        & $powerShellExecutable -NoLogo -NoProfile -ExecutionPolicy Bypass -File $updateHelperPath -RuntimeRoot $runtimeRoot -AppRoot $appRoot -NodePath $nodePath -NpmPath $npmPath -ModulePath $updateHelperModulePath -Portable:$isPortableRuntime
        $updateExitCode = $LASTEXITCODE
    }
    finally {
        if (Test-Path -LiteralPath $updateHelperPath -PathType Leaf) { Remove-Item -LiteralPath $updateHelperPath -Force }
        if (Test-Path -LiteralPath $updateHelperModulePath -PathType Leaf) { Remove-Item -LiteralPath $updateHelperModulePath -Force }
    }
    if ($updateExitCode -eq 10) {
        $updateApplied = $true
    }
    elseif ($updateExitCode -ne 0) {
        throw "Le contrôle des mises à jour a échoué avec le code $updateExitCode."
    }
    if (-not $updateApplied) {
        $env:POWERSHELL_MCP_EXECUTABLE = $powerShellExecutable
    $env:CONTROL_PLANE_TUNNEL_ID = $config.tunnelId

    $env:CONTROL_PLANE_API_KEY = Unprotect-LocalSecret -Path $secretPath
    if ([string]::IsNullOrWhiteSpace($env:CONTROL_PLANE_API_KEY)) {
        throw "La clé runtime déchiffrée est vide."
    }

    Write-Information -MessageData "=== PowerShell MCP Windows ===" -InformationAction Continue
    Write-Information -MessageData "Tunnel indépendant : $($config.tunnelId)" -InformationAction Continue
    Write-Information -MessageData "Exécution administrateur : activée" -InformationAction Continue
    if ($isPortableRuntime) {
        Write-Information -MessageData "Mode portable : $runtimeRoot" -InformationAction Continue
    }
    Write-Information -MessageData "Moteur PowerShell MCP : $powerShellExecutable" -InformationAction Continue
    Write-Information -MessageData "Garder cette fenêtre ouverte. Ctrl+C arrête le tunnel et le MCP." -InformationAction Continue
    Write-Information -MessageData "" -InformationAction Continue

    $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
    Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "state")
    Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "state") | Out-Null
    if ($doctorExitCode -ne 0) {
        throw "Le diagnostic du tunnel a échoué. Le serveur MCP n'a pas été démarré."
    }

    Push-Location $appRoot
    try {
        $runExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("run", "--profile", $profileName, "--log.level=info", "--log.format=json") -Component "TUNNEL"
        if ($runExitCode -ne 0) {
            throw "tunnel-client s'est arrêté avec le code $runExitCode."
        }
    }
    finally {
        Pop-Location
        Protect-PowerShellMcpRuntimeForMode -Path (Join-Path $runtimeRoot "state")
        Assert-PowerShellMcpRuntimeTreeForMode -Path (Join-Path $runtimeRoot "state") | Out-Null
    }
    }
}
finally {
    Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
}

if ($updateApplied) {
    & $powerShellExecutable -NoLogo -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    exit $LASTEXITCODE
}
