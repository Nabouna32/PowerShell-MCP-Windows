#requires -Version 5.1
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

$repoRoot = Split-Path -Parent $PSScriptRoot
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretPath = Join-Path $localRoot "secrets\control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryPath = Join-Path $localRoot "bin\tunnel-client.exe"
$profileName = "powershell-recovery"

$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath
if ($null -ne $hostExitCode) {
    exit $hostExitCode
}

$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
    if (-not (Test-Path -LiteralPath $binaryPath -PathType Leaf)) {
        throw "tunnel-client est absent. Lancer Setup.cmd une première fois."
    }
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "La configuration locale est absente. Lancer Setup.cmd."
    }
    if (-not (Test-Path -LiteralPath $secretPath -PathType Leaf)) {
        throw "La clé runtime chiffrée est absente. Lancer Setup.cmd."
    }
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot "node_modules") -PathType Container)) {
        throw "Les dépendances Node.js sont absentes. Lancer Setup.cmd."
    }

    $config = Read-TunnelConfiguration -Path $configPath -ExpectedProfile $profileName
    $powerShellExecutable = Resolve-PowerShellMcpExecutable -Configuration $config
    $env:POWERSHELL_MCP_EXECUTABLE = $powerShellExecutable
    $env:CONTROL_PLANE_TUNNEL_ID = $config.tunnelId

    $env:CONTROL_PLANE_API_KEY = Unprotect-LocalSecret -Path $secretPath
    if ([string]::IsNullOrWhiteSpace($env:CONTROL_PLANE_API_KEY)) {
        throw "La clé runtime déchiffrée est vide."
    }

    Write-Host "=== PowerShell MCP Windows ===" -ForegroundColor Cyan
    Write-Host "Tunnel indépendant : $($config.tunnelId)" -ForegroundColor Gray
    Write-Host "Exécution administrateur : activée" -ForegroundColor Green
    Write-Host "Moteur PowerShell MCP : $powerShellExecutable" -ForegroundColor Gray
    Write-Host "Garder cette fenêtre ouverte. Ctrl+C arrête le tunnel et le MCP." -ForegroundColor DarkGray
    Write-Host ""

    $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
    if ($doctorExitCode -ne 0) {
        throw "Le diagnostic du tunnel a échoué. Le serveur MCP n'a pas été démarré."
    }

    Push-Location $repoRoot
    try {
        $runExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("run", "--profile", $profileName, "--log.level=info", "--log.format=json") -Component "TUNNEL"
        if ($runExitCode -ne 0) {
            throw "tunnel-client s'est arrêté avec le code $runExitCode."
        }
    }
    finally {
        Pop-Location
    }
}
finally {
    Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
}
