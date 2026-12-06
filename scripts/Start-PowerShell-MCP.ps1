#requires -Version 5.1
$ErrorActionPreference = "Stop"
$programFilesRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
if ([string]::IsNullOrWhiteSpace($programFilesRoot)) {
    throw "Le chemin système Program Files est introuvable ; le runtime protégé est indisponible."
}
$programFilesRoot = [IO.Path]::GetFullPath($programFilesRoot)
$runtimeRoot = Join-Path $programFilesRoot "PowerShell-MCP-Windows"
$runtimeScripts = Join-Path $runtimeRoot "scripts"
if (-not [IO.Path]::GetFullPath($PSScriptRoot).Equals([IO.Path]::GetFullPath($runtimeScripts), [StringComparison]::OrdinalIgnoreCase)) {
    throw "Le serveur ne peut pas être lancé depuis le dépôt modifiable. Utilisez Start.cmd pour démarrer l'installation protégée."
}
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

$appRoot = Join-Path $runtimeRoot "app"
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretPath = Join-Path $localRoot "secrets\control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryPath = Join-Path $runtimeRoot "bin\tunnel-client.exe"
$profileName = "powershell-recovery"

Assert-PowerShellMcpTrustedPath -Path $runtimeRoot -AllowedRoots @($programFilesRoot) | Out-Null
Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
Assert-PowerShellMcpTrustedExecutable -Path $PSCommandPath -AllowedRoots @($runtimeRoot) | Out-Null
Assert-PowerShellMcpTrustedExecutable -Path (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -AllowedRoots @($runtimeRoot) | Out-Null
Assert-PowerShellMcpTrustedExecutable -Path (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -AllowedRoots @($runtimeRoot) | Out-Null
Assert-PowerShellMcpTrustedTree -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "profiles") -AllowedRoots @($runtimeRoot) | Out-Null
Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null

$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath
if ($null -ne $hostExitCode) {
    exit $hostExitCode
}

$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
    Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "state")
    Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "La configuration locale est absente. Lancer Setup.cmd."
    }
    if (-not (Test-Path -LiteralPath $secretPath -PathType Leaf)) {
        throw "La clé runtime chiffrée est absente. Lancer Setup.cmd."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $appRoot "node_modules") -PathType Container)) {
        throw "Les dépendances Node.js de l'installation protégée sont absentes. Relancer Setup.cmd."
    }

    Assert-PowerShellMcpTrustedPath -Path $runtimeRoot -AllowedRoots @($programFilesRoot) | Out-Null
    Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedPath -Path (Join-Path $appRoot "node_modules") -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path $PSCommandPath -AllowedRoots @($runtimeRoot) | Out-Null
    Assert-PowerShellMcpTrustedExecutable -Path $binaryPath -AllowedRoots @($runtimeRoot) | Out-Null

    $config = Read-TunnelConfiguration -Path $configPath -ExpectedProfile $profileName
    if ([string]::IsNullOrWhiteSpace([string]$config.nodeExecutable)) {
        throw "La configuration ne référence pas un Node.js protégé. Relancer Setup.cmd pour migrer l'installation."
    }
    $nodePath = Assert-PowerShellMcpTrustedExecutable -Path ([string]$config.nodeExecutable) -AllowedRoots (Get-PowerShellMcpProgramFilesRoots)
    $nodeVersion = (& $nodePath --version).Trim()
    if ($LASTEXITCODE -ne 0 -or $nodeVersion -notmatch "^v(?<version>\d+\.\d+\.\d+)$" -or [version]$Matches.version -lt [version]"22.0.0") {
        throw "Le Node.js configuré n'est pas disponible ou n'est plus compatible : $nodePath"
    }
    $serverPath = Join-Path $appRoot "src\server.mjs"
    Assert-PowerShellMcpTrustedExecutable -Path $serverPath -AllowedRoots @($runtimeRoot) | Out-Null
    Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $runtimeRoot

    $powerShellExecutable = Resolve-PowerShellMcpExecutable -Configuration $config
    Assert-PowerShellMcpTrustedExecutable -Path $powerShellExecutable -AllowedRoots ((Get-PowerShellMcpProgramFilesRoots) + @((Get-PowerShellMcpWindowsRoot))) | Out-Null
    $env:POWERSHELL_MCP_EXECUTABLE = $powerShellExecutable
    $env:CONTROL_PLANE_TUNNEL_ID = $config.tunnelId

    $env:CONTROL_PLANE_API_KEY = Unprotect-LocalSecret -Path $secretPath
    if ([string]::IsNullOrWhiteSpace($env:CONTROL_PLANE_API_KEY)) {
        throw "La clé runtime déchiffrée est vide."
    }

    Write-Information -MessageData "=== PowerShell MCP Windows ===" -InformationAction Continue
    Write-Information -MessageData "Tunnel indépendant : $($config.tunnelId)" -InformationAction Continue
    Write-Information -MessageData "Exécution administrateur : activée" -InformationAction Continue
    Write-Information -MessageData "Moteur PowerShell MCP : $powerShellExecutable" -InformationAction Continue
    Write-Information -MessageData "Garder cette fenêtre ouverte. Ctrl+C arrête le tunnel et le MCP." -InformationAction Continue
    Write-Information -MessageData "" -InformationAction Continue

    $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
    Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "state")
    Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null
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
        Protect-PowerShellMcpRuntime -Path (Join-Path $runtimeRoot "state")
        Assert-PowerShellMcpTrustedTree -Path (Join-Path $runtimeRoot "state") -AllowedRoots @($runtimeRoot) | Out-Null
    }
}
finally {
    Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
}
