#requires -Version 5.1
param([switch]$WaitAtEnd, [switch]$LoadFunctionsOnly)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Windows.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "PowerShell-MCP-Presentation.psm1") -Force

$repoRoot = Split-Path -Parent $PSScriptRoot
$localRoot = Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows"
$secretDirectory = Join-Path $localRoot "secrets"
$secretPath = Join-Path $secretDirectory "control-plane-api-key.dpapi"
$configPath = Join-Path $localRoot "config.json"
$binaryDirectory = Join-Path $localRoot "bin"
$profileName = "powershell-recovery"

function Install-NodeDependency {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$NpmCommandPath)

    if ([IO.Path]::GetExtension($NpmCommandPath) -notin @('.cmd', '.exe')) {
        throw 'Le lanceur npm doit être npm.cmd ou npm.exe. Le script npm.ps1 ne doit pas être exécuté depuis Setup.'
    }

    & $NpmCommandPath ci --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) {
        throw "L'installation des dépendances Node.js a échoué avec le code $LASTEXITCODE."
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

$hostExitCode = Invoke-PowerShellMcpHostSelection -ScriptPath $PSCommandPath -ScriptArguments @("-WaitAtEnd")
if ($null -ne $hostExitCode) {
    exit $hostExitCode
}

New-Item -ItemType Directory -Force -Path $localRoot | Out-Null
$runtimeLock = Enter-PowerShellMcpRuntimeLock -Path (Join-Path $localRoot "runtime.lock")
try {
    Write-Information -MessageData "=== Installation PowerShell MCP Windows ===" -InformationAction Continue

    $nodeCommand = Get-Command "node.exe" -CommandType Application -ErrorAction Stop
    $npmCommand = Get-Command "npm.cmd" -CommandType Application -ErrorAction Stop
    $nodeVersion = (& $nodeCommand.Source --version).Trim()
    if ($LASTEXITCODE -ne 0 -or [version]($nodeVersion.TrimStart("v")) -lt [version]"22.0") {
        throw "Node.js 22 ou supérieur est requis. Version détectée : $nodeVersion"
    }

    Push-Location $repoRoot
    try {
        Install-NodeDependency -NpmCommandPath $npmCommand.Source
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

    $powerShellExecutable = Select-PowerShellExecutable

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
        $initExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("init", "--sample", "sample_mcp_stdio_local", "--profile", $profileName, "--tunnel-id", $tunnelId, "--mcp-command", $mcpCommand, "--control-plane-api-key-ref", "env:CONTROL_PLANE_API_KEY", "--force") -Component "INSTALLATION"
        if ($initExitCode -ne 0) {
            throw "La création du profil tunnel-client a échoué."
        }

        $doctorExitCode = Invoke-TunnelClientWithPresentation -CommandPath $binaryPath -Arguments @("doctor", "--profile", $profileName, "--explain") -Component "DIAGNOSTIC"
        if ($doctorExitCode -ne 0) {
            throw "Le diagnostic tunnel-client a échoué. Lire les détails ci-dessus avant de relancer Setup.cmd."
        }

        Write-Information -MessageData "" -InformationAction Continue
        Write-Information -MessageData "Installation terminée. Double-cliquer sur Start.cmd pour démarrer le tunnel et le MCP." -InformationAction Continue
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
