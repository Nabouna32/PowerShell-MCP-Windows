#requires -Version 5.1
$ErrorActionPreference = "Stop"
$runtimeRoot = Split-Path -Parent $PSScriptRoot
$runtimeScripts = $PSScriptRoot
$appRoot = $runtimeRoot
$localRoot = Join-Path $runtimeRoot ".powershell-mcp-data"
$secretPath = Join-Path $localRoot "secrets\control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryPath = Join-Path $runtimeRoot "bin\tunnel-client.exe"
$profileName = "powershell-recovery"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath
if ($null -ne $hostExitCode) { exit $hostExitCode }

$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
$updateApplied = $false
try {
    foreach ($requiredPath in @($configPath, $secretPath, $binaryPath, (Join-Path $appRoot "node_modules"), (Join-Path $appRoot "src\server.mjs"))) {
        if (-not (Test-Path -LiteralPath $requiredPath)) { throw "Élément requis absent : $requiredPath. Lancez Setup.cmd." }
    }

    $config = Read-TunnelConfiguration -Path $configPath -ExpectedProfile $profileName
    $nodeRuntime = Resolve-PowerShellMcpNodeRuntime -RuntimeRoot $runtimeRoot -Portable
    $nodePath = $nodeRuntime.NodePath
    $npmPath = $nodeRuntime.NpmPath
    $powerShellExecutable = Resolve-PowerShellMcpExecutable -Configuration $config
    Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $runtimeRoot -Portable
    Initialize-PowerShellMcpTunnelEnvironment -RuntimeRoot $runtimeRoot -Portable

    $updateScriptPath = Join-Path $PSScriptRoot "Update-PowerShell-MCP.ps1"
    $updateModulePath = Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1"
    $updateHelperId = [guid]::NewGuid().ToString("N")
    $updateHelperPath = Join-Path (Join-Path $runtimeRoot "temp") ("update-helper-" + $updateHelperId + ".ps1")
    $updateHelperModulePath = Join-Path (Join-Path $runtimeRoot "temp") ("update-module-" + $updateHelperId + ".psm1")
    try {
        Copy-Item -LiteralPath $updateScriptPath -Destination $updateHelperPath
        Copy-Item -LiteralPath $updateModulePath -Destination $updateHelperModulePath
        & $powerShellExecutable -NoLogo -NoProfile -ExecutionPolicy Bypass -File $updateHelperPath -RuntimeRoot $runtimeRoot -AppRoot $appRoot -NodePath $nodePath -NpmPath $npmPath -ModulePath $updateHelperModulePath -Portable
        $updateExitCode = $LASTEXITCODE
    }
    finally {
        if (Test-Path -LiteralPath $updateHelperPath -PathType Leaf) { Remove-Item -LiteralPath $updateHelperPath -Force }
        if (Test-Path -LiteralPath $updateHelperModulePath -PathType Leaf) { Remove-Item -LiteralPath $updateHelperModulePath -Force }
    }

    if ($updateExitCode -eq 10) { $updateApplied = $true }
    elseif ($updateExitCode -ne 0) { throw "Le contrôle des mises à jour a échoué avec le code $updateExitCode." }

    if (-not $updateApplied) {
        $env:POWERSHELL_MCP_EXECUTABLE = $powerShellExecutable
        $env:CONTROL_PLANE_TUNNEL_ID = $config.tunnelId
        $env:CONTROL_PLANE_API_KEY = Unprotect-LocalSecret -Path $secretPath
        if ([string]::IsNullOrWhiteSpace($env:CONTROL_PLANE_API_KEY)) { throw "La clé runtime déchiffrée est vide." }

        Write-Information -MessageData "=== PowerShell MCP Windows ===" -InformationAction Continue
        Write-Information -MessageData "Tunnel : $($config.tunnelId)" -InformationAction Continue
        Write-Information -MessageData "Exécution administrateur : activée" -InformationAction Continue
        Write-Information -MessageData "Dossier portable : $runtimeRoot" -InformationAction Continue
        Write-Information -MessageData "Moteur PowerShell : $powerShellExecutable" -InformationAction Continue
        Write-Information -MessageData "Garder cette fenêtre ouverte. Ctrl+C arrête le tunnel et le MCP." -InformationAction Continue

        $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
        if ($doctorExitCode -ne 0) { throw "Le diagnostic du tunnel a échoué. Le serveur MCP n'a pas été démarré." }

        Push-Location $appRoot
        try {
            $runExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("run", "--profile", $profileName, "--log.level=info", "--log.format=json") -Component "TUNNEL"
            if ($runExitCode -ne 0) { throw "tunnel-client s'est arrêté avec le code $runExitCode." }
        }
        finally { Pop-Location }
    }
}
finally {
    Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
}

if ($updateApplied) {
    & $powerShellExecutable -NoLogo -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    exit $LASTEXITCODE
}
