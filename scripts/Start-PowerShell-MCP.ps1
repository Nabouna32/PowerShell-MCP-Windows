#requires -Version 5.1
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)

$repoRoot = Split-Path -Parent $PSScriptRoot
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretPath = Join-Path $localRoot "secrets\control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryPath = Join-Path $localRoot "bin\tunnel-client.exe"
$profileName = "powershell-recovery"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $arguments -WorkingDirectory $repoRoot
    exit 0
}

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

Add-Type -AssemblyName System.Security
$encryptedKey = (Get-Content -LiteralPath $secretPath -Raw).Trim()
$protectedBytes = [Convert]::FromBase64String($encryptedKey)
$plainBytes = [Security.Cryptography.ProtectedData]::Unprotect(
    $protectedBytes,
    $null,
    [Security.Cryptography.DataProtectionScope]::CurrentUser
)
try {
    $env:CONTROL_PLANE_API_KEY = [Text.Encoding]::Unicode.GetString($plainBytes)
}
finally {
    [Array]::Clear($protectedBytes, 0, $protectedBytes.Length)
    [Array]::Clear($plainBytes, 0, $plainBytes.Length)
}
if ([string]::IsNullOrWhiteSpace($env:CONTROL_PLANE_API_KEY)) {
    throw "La clé runtime déchiffrée est vide."
}

$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$env:CONTROL_PLANE_TUNNEL_ID = $config.tunnelId

Write-Host "=== PowerShell MCP Windows ===" -ForegroundColor Cyan
Write-Host "Tunnel indépendant : $($config.tunnelId)"
Write-Host "Exécution administrateur : activée"
Write-Host "Garder cette fenêtre ouverte. Ctrl+C arrête le tunnel et le MCP."
Write-Host ""

& $binaryPath doctor --profile $profileName --explain
if ($LASTEXITCODE -ne 0) {
    throw "Le diagnostic du tunnel a échoué. Le serveur MCP n'a pas été démarré."
}

Push-Location $repoRoot
try {
    & $binaryPath run --profile $profileName --log.level=info --log.format=struct-text
    if ($LASTEXITCODE -ne 0) {
        throw "tunnel-client s'est arrêté avec le code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}
