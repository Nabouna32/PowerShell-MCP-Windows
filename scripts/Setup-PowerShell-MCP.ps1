#requires -Version 5.1
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)

$repoRoot = Split-Path -Parent $PSScriptRoot
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretDirectory = Join-Path $localRoot "secrets"
$secretPath = Join-Path $secretDirectory "control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryDirectory = Join-Path $localRoot "bin"
$profileName = "powershell-recovery"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $arguments -WorkingDirectory $repoRoot
    exit 0
}

Write-Host "=== Installation PowerShell MCP Windows ===" -ForegroundColor Cyan

$nodeCommand = Get-Command "node.exe" -ErrorAction Stop
$npmCommand = Get-Command "npm" -ErrorAction Stop
$nodeVersion = (& $nodeCommand.Source --version).Trim()
if ([version]($nodeVersion.TrimStart("v")) -lt [version]"22.0") {
    throw "Node.js 22 ou supérieur est requis. Version détectée : $nodeVersion"
}

Push-Location $repoRoot
try {
    & $npmCommand.Source install --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) {
        throw "L'installation des dépendances Node.js a échoué."
    }
}
finally {
    Pop-Location
}

New-Item -ItemType Directory -Force -Path $localRoot, $secretDirectory, $binaryDirectory | Out-Null

$architecture = $env:PROCESSOR_ARCHITEW6432
if ([string]::IsNullOrWhiteSpace($architecture)) {
    $architecture = $env:PROCESSOR_ARCHITECTURE
}
$assetArchitecture = switch ($architecture.ToUpperInvariant()) {
    "AMD64" { "amd64" }
    "ARM64" { "arm64" }
    default { throw "Architecture Windows non prise en charge : $architecture" }
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$release = Invoke-RestMethod -Uri "https://api.github.com/repos/openai/tunnel-client/releases/latest" -Headers @{ "User-Agent" = "PowerShell-MCP-Windows" }
$assetName = "tunnel-client-$($release.tag_name)-windows-$assetArchitecture.zip"
$asset = @($release.assets | Where-Object { $_.name -eq $assetName })[0]
if ($null -eq $asset -or [string]::IsNullOrWhiteSpace($asset.digest)) {
    throw "L'archive officielle $assetName ou son empreinte SHA-256 est introuvable."
}

$downloadPath = Join-Path ([IO.Path]::GetTempPath()) $assetName
$extractPath = Join-Path ([IO.Path]::GetTempPath()) ("powershell-mcp-" + [guid]::NewGuid().ToString("N"))
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $downloadPath -UseBasicParsing
$sha256 = [Security.Cryptography.SHA256]::Create()
try {
    $downloadStream = [IO.File]::OpenRead($downloadPath)
    try {
        $hashBytes = $sha256.ComputeHash($downloadStream)
        $actualHash = [BitConverter]::ToString($hashBytes).Replace("-", "").ToLowerInvariant()
    }
    finally {
        $downloadStream.Dispose()
    }
}
finally {
    $sha256.Dispose()
}
$expectedHash = $asset.digest -replace "^sha256:", ""
if ($actualHash -ne $expectedHash.ToLowerInvariant()) {
    throw "La vérification SHA-256 de tunnel-client a échoué."
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($downloadPath, $extractPath)
$binary = Get-ChildItem -LiteralPath $extractPath -Filter "tunnel-client.exe" -File -Recurse | Select-Object -First 1
if ($null -eq $binary) {
    throw "tunnel-client.exe est absent de l'archive officielle."
}
$binaryPath = Join-Path $binaryDirectory "tunnel-client.exe"
Copy-Item -LiteralPath $binary.FullName -Destination $binaryPath -Force
Remove-Item -LiteralPath $downloadPath, $extractPath -Recurse -Force

$tunnelId = $env:CONTROL_PLANE_TUNNEL_ID
if ([string]::IsNullOrWhiteSpace($tunnelId)) {
    $tunnelId = Read-Host "Identifiant du NOUVEAU tunnel OpenAI dédié à PowerShell MCP"
}
if ($tunnelId -notmatch "^tunnel_[A-Za-z0-9_-]+$") {
    throw "L'identifiant de tunnel ne respecte pas le format attendu tunnel_..."
}

function Read-SecureKey {
    $secureString = [Security.SecureString]::new()
    Write-Host "Clé runtime OpenAI (saisie masquée, aucun caractère affiché) : " -NoNewline
    while ($true) {
        $keyInfo = [Console]::ReadKey($true)
        if ($keyInfo.Key -eq [ConsoleKey]::Enter) {
            break
        }
        if ($keyInfo.Key -eq [ConsoleKey]::Backspace) {
            if ($secureString.Length -gt 0) {
                $secureString.RemoveAt($secureString.Length - 1)
            }
            continue
        }
        if ($keyInfo.KeyChar -ne [char]0) {
            $secureString.AppendChar($keyInfo.KeyChar)
        }
    }
    Write-Host ""
    $secureString.MakeReadOnly()
    return $secureString
}

Write-Host "La clé runtime sera saisie sans aucun affichage et protégée par DPAPI CurrentUser."
$secureKey = Read-SecureKey
if ($secureKey.Length -eq 0) {
    throw "La clé runtime OpenAI est vide."
}

Add-Type -AssemblyName System.Security
$keyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
$keyBytes = [byte[]]::new($secureKey.Length * 2)
try {
    [Runtime.InteropServices.Marshal]::Copy($keyPointer, $keyBytes, 0, $keyBytes.Length)
    $protectedBytes = [Security.Cryptography.ProtectedData]::Protect(
        $keyBytes,
        $null,
        [Security.Cryptography.DataProtectionScope]::CurrentUser
    )
    $encryptedKey = [Convert]::ToBase64String($protectedBytes)
    Set-Content -LiteralPath $secretPath -Value $encryptedKey -Encoding ASCII
}
finally {
    [Array]::Clear($keyBytes, 0, $keyBytes.Length)
    if ($null -ne $protectedBytes) {
        [Array]::Clear($protectedBytes, 0, $protectedBytes.Length)
    }
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($keyPointer)
}

$config = [ordered]@{
    tunnelId = $tunnelId
    profile = $profileName
    updatedAt = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
}
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8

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
$mcpCommand = '"' + $nodePath.Replace("\", "/") + '" "' + $serverPath.Replace("\", "/") + '"'

& $binaryPath init --sample "sample_mcp_stdio_local" --profile $profileName --tunnel-id $tunnelId --mcp-command $mcpCommand --control-plane-api-key-ref "env:CONTROL_PLANE_API_KEY" --force
if ($LASTEXITCODE -ne 0) {
    throw "La création du profil tunnel-client a échoué."
}

& $binaryPath doctor --profile $profileName --explain
if ($LASTEXITCODE -ne 0) {
    throw "Le diagnostic tunnel-client a échoué. Lire les détails ci-dessus avant de relancer Setup.cmd."
}

Write-Host ""
Write-Host "Installation terminée. Double-cliquer sur Start.cmd pour démarrer le tunnel et le MCP." -ForegroundColor Green
Write-Host "Profil : $profileName"
Write-Host "Tunnel : $tunnelId"
Write-Host "Clé runtime : enregistrée chiffrée DPAPI CurrentUser, jamais écrite en clair sur disque."
