$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "..\scripts\PowerShell-MCP-Windows.psm1") -Force
. (Join-Path $PSScriptRoot "..\scripts\Setup-PowerShell-MCP.ps1") -LoadFunctionsOnly

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

$versionCompatibilityCases = @(
    @{ Output = "PowerShell 7.0.0"; Expected = $true; Tested = $true }
    @{ Output = "PowerShell 7.6.5"; Expected = $true; Tested = $false }
    @{ Output = "PowerShell 7.7.0-preview.5"; Expected = $true; Tested = $false }
    @{ Output = "PowerShell 8.0.0-beta.1"; Expected = $false; Tested = $false }
    @{ Output = "PowerShell 6.2.0"; Expected = $false; Tested = $false }
    @{ Output = "PowerShell 7.0.0-preview.1"; Expected = $false; Tested = $false }
    @{ Output = "PowerShell version inconnue"; Expected = $false; Tested = $false }
)
foreach ($versionCase in $versionCompatibilityCases) {
    $versionStatus = Get-PowerShellMcpVersionStatus -VersionOutput $versionCase.Output
    Assert-True (($null -ne $versionStatus) -eq $versionCase.Expected) "La détection du minimum technique est incorrecte pour $($versionCase.Output)."
    if ($versionCase.Expected) {
        Assert-True ($versionStatus.IsTested -eq $versionCase.Tested) "La détection de présence dans la matrice CI est incorrecte pour $($versionCase.Output)."
    }
}

$runtimeCandidates = @(
    [pscustomobject]@{
        Source = "C:\PowerShell\7.6.6\pwsh.exe"
        VersionStatus = Get-PowerShellMcpVersionStatus -VersionOutput "PowerShell 7.6.6"
    }
    [pscustomobject]@{
        Source = "C:\PowerShell\7.7.0-preview.5\pwsh.exe"
        VersionStatus = Get-PowerShellMcpVersionStatus -VersionOutput "PowerShell 7.7.0-preview.5"
    }
    [pscustomobject]@{
        Source = "C:\PowerShell\7.7.0\pwsh.exe"
        VersionStatus = Get-PowerShellMcpVersionStatus -VersionOutput "PowerShell 7.7.0"
    }
)
$selectedRuntime = Select-PowerShellMcpVersion -Candidates $runtimeCandidates
Assert-True ($selectedRuntime.Source -eq "C:\PowerShell\7.7.0\pwsh.exe") "Setup n'a pas privilégié la version stable la plus récente face à une LTS plus ancienne et une préversion de même version."

function ConvertTo-KeyInfo {
    param([ConsoleKey]$Key, [char]$Character = [char]0)
    return [pscustomobject]@{ Key = $Key; KeyChar = $Character }
}

function Convert-SecureStringToPlainText {
    param([Security.SecureString]$Value)
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ("powershell-mcp-ci-" + [guid]::NewGuid().ToString("N"))
[void](New-Item -ItemType Directory -Path $temporaryRoot)
try {
    $identifierKeys = @(
        (ConvertTo-KeyInfo ([ConsoleKey]::T) 't'),
        (ConvertTo-KeyInfo ([ConsoleKey]::U) 'u'),
        (ConvertTo-KeyInfo ([ConsoleKey]::N) 'n'),
        (ConvertTo-KeyInfo ([ConsoleKey]::N) 'n'),
        (ConvertTo-KeyInfo ([ConsoleKey]::E) 'e'),
        (ConvertTo-KeyInfo ([ConsoleKey]::L) 'l'),
        (ConvertTo-KeyInfo ([ConsoleKey]::OemMinus) '_'),
        (ConvertTo-KeyInfo ([ConsoleKey]::D1) '1'),
        (ConvertTo-KeyInfo ([ConsoleKey]::Backspace)),
        (ConvertTo-KeyInfo ([ConsoleKey]::D2) '2'),
        (ConvertTo-KeyInfo ([ConsoleKey]::Enter))
    )
    $identifierState = [pscustomobject]@{ Keys = $identifierKeys; Index = 0 }
    $identifierOutput = [Text.StringBuilder]::new()
    $identifierReader = { $item = $identifierState.Keys[$identifierState.Index]; $identifierState.Index++; return $item }
    $identifierWriter = { param([string]$Text) [void]$identifierOutput.Append($Text) }
    $tunnelId = Read-MaskedInput -Prompt "Tunnel" -ReadKey $identifierReader -WriteText $identifierWriter
    Assert-True ($tunnelId -eq "tunnel_2") "La saisie masquée de l'identifiant ou le retour arrière est incorrect."
    Assert-True ($identifierOutput.ToString().Contains("*")) "L'identifiant n'a pas affiché d'astérisques."
    Assert-True ($identifierOutput.ToString().Contains("`b `b")) "Le retour arrière n'a pas effacé le masque visuel."

    $runtimeText = "runtime-secret"
    $runtimeKeys = @()
    foreach ($character in $runtimeText.Substring(0, $runtimeText.Length - 1).ToCharArray()) {
        $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::A) $character)
    }
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::X) 'x')
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::Backspace))
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::T) $runtimeText[$runtimeText.Length - 1])
    $runtimeKeys += (ConvertTo-KeyInfo ([ConsoleKey]::Enter))
    $runtimeState = [pscustomobject]@{ Keys = $runtimeKeys; Index = 0 }
    $runtimeOutput = [Text.StringBuilder]::new()
    $runtimeReader = { $item = $runtimeState.Keys[$runtimeState.Index]; $runtimeState.Index++; return $item }
    $runtimeWriter = { param([string]$Text) [void]$runtimeOutput.Append($Text) }
    $secureKey = Read-MaskedInput -Prompt "Runtime" -AsSecureString -ReadKey $runtimeReader -WriteText $runtimeWriter
    Assert-True ($secureKey -is [Security.SecureString]) "La clé runtime n'est pas conservée en SecureString."
    Assert-True ((Convert-SecureStringToPlainText $secureKey) -ceq $runtimeText) "La saisie runtime a altéré la clé."
    Assert-True ($runtimeOutput.ToString().Contains("*")) "La clé runtime n'a pas affiché d'astérisques."
    Assert-True ($runtimeOutput.ToString().Contains("`b `b")) "Le retour arrière de la clé runtime n'a pas effacé le masque visuel."
    Assert-True (-not $runtimeOutput.ToString().Contains($runtimeText)) "La clé runtime a été affichée en clair."

    $runtimeLockPath = Join-Path $temporaryRoot "runtime.lock"
    $runtimeLock = Enter-PowerShellMcpRuntimeLock -Path $runtimeLockPath
    try {
        $duplicateLockRejected = $false
        try {
            $duplicateLock = Enter-PowerShellMcpRuntimeLock -Path $runtimeLockPath
            Exit-PowerShellMcpRuntimeLock -Lock $duplicateLock
        }
        catch {
            $duplicateLockRejected = $_.Exception.Message -match "Une autre installation ou instance de tunnel peut déjà être active"
        }
        Assert-True $duplicateLockRejected "Une deuxième instance a pu acquérir le verrou d'exécution."
    }
    finally {
        Exit-PowerShellMcpRuntimeLock -Lock $runtimeLock
    }
    $releasedLock = Enter-PowerShellMcpRuntimeLock -Path $runtimeLockPath
    Exit-PowerShellMcpRuntimeLock -Lock $releasedLock

    $powerShellExecutableName = if ($PSVersionTable.PSVersion.Major -ge 6) { "pwsh.exe" } else { "powershell.exe" }
    $powerShellExecutable = Join-Path $PSHOME $powerShellExecutableName
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        $selectedExistingEngine = Select-PowerShellExecutable -PowerShellDirectory $temporaryRoot -AssetArchitecture "x64" -CurrentExecutable $powerShellExecutable -PromptReader { "1" }
        $selectedVersionOutput = (& $selectedExistingEngine --version).Trim()
        $selectedVersionStatus = Get-PowerShellMcpVersionStatus -VersionOutput $selectedVersionOutput
        Assert-True ($null -ne $selectedVersionStatus) "Setup n'a pas sélectionné une installation PowerShell 7 compatible."
        Assert-True ($selectedVersionStatus.CoreVersion -ge $PSVersionTable.PSVersion) "Setup n'a pas privilégié la version PowerShell 7 compatible la plus récente détectée."
        $legacyChoice = if ($selectedVersionStatus.CoreVersion -lt [version]"7.6.6") { "4" } elseif ($selectedVersionStatus.CoreVersion -lt [version]"7.7.0" -or ($selectedVersionStatus.CoreVersion -eq [version]"7.7.0" -and $selectedVersionStatus.IsPrerelease)) { "3" } else { "2" }
        $selectedLegacyEngine = Select-PowerShellExecutable -PowerShellDirectory $temporaryRoot -AssetArchitecture "x64" -CurrentExecutable $powerShellExecutable -PromptReader { $legacyChoice }
        $expectedLegacyEngineFromSetup = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        Assert-True ($selectedLegacyEngine -eq [IO.Path]::GetFullPath($expectedLegacyEngineFromSetup)) "Setup ne permet pas de conserver explicitement Windows PowerShell 5.1."
    }
    $processToStop = Start-Process -FilePath $powerShellExecutable -ArgumentList @("-NoProfile", "-Command", "Start-Sleep -Seconds 30") -WindowStyle Hidden -PassThru
    Stop-PowerShellMcpProcessTree -ProcessId $processToStop.Id
    Assert-True ($processToStop.WaitForExit(5000)) "Le processus de test n'a pas été arrêté avec son arbre."
    Assert-True $processToStop.HasExited "Le processus de test est toujours actif après la terminaison."
    $processToStop.Dispose()

    $secretPath = Join-Path $temporaryRoot "runtime.dpapi"
    Protect-LocalSecret -SecureValue $secureKey -Path $secretPath
    $encryptedContent = [IO.File]::ReadAllText($secretPath)
    Assert-True (-not $encryptedContent.Contains($runtimeText)) "Le fichier DPAPI contient la clé en clair."
    Assert-True ((Unprotect-LocalSecret -Path $secretPath) -ceq $runtimeText) "Le test DPAPI aller-retour a échoué."
    [IO.File]::WriteAllText($secretPath, "invalid-base64")
    $corruptSecretRejected = $false
    try { Unprotect-LocalSecret -Path $secretPath | Out-Null }
    catch { $corruptSecretRejected = $true }
    Assert-True $corruptSecretRejected "Un fichier DPAPI corrompu a été accepté."

    $archiveSource = Join-Path $temporaryRoot "archive-source"
    [void](New-Item -ItemType Directory -Path $archiveSource)
    $fixturePath = Join-Path $archiveSource "fixture.txt"
    [IO.File]::WriteAllText($fixturePath, "archive-integrity-fixture")
    $fixtureDigest = Get-FileSha256 -Path $fixturePath
    Assert-True ((Assert-FileSha256 -Path $fixturePath -ExpectedDigest ("sha256:" + $fixtureDigest)) -eq $fixtureDigest) "La vérification SHA-256 valide a échoué."
    $badDigestRejected = $false
    try { Assert-FileSha256 -Path $fixturePath -ExpectedDigest ("sha256:" + ("0" * 64)) | Out-Null }
    catch { $badDigestRejected = $true }
    Assert-True $badDigestRejected "Une archive avec une empreinte incorrecte a été acceptée."

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archivePath = Join-Path $temporaryRoot "fixture.zip"
    $extractPath = Join-Path $temporaryRoot "extracted"
    [IO.Compression.ZipFile]::CreateFromDirectory($archiveSource, $archivePath)
    [IO.Compression.ZipFile]::ExtractToDirectory($archivePath, $extractPath)
    Assert-True ([IO.File]::ReadAllText((Join-Path $extractPath "fixture.txt")) -eq "archive-integrity-fixture") "L'extraction ZIP de test a altéré le contenu."

    $configPath = Join-Path $temporaryRoot "config.json"
    $missingConfigurationRejected = $false
    try { Read-TunnelConfiguration -Path $configPath | Out-Null }
    catch { $missingConfigurationRejected = $true }
    Assert-True $missingConfigurationRejected "Une configuration absente a été acceptée."
    '{"tunnelId":"tunnel_test_123","profile":"powershell-recovery"}' | Set-Content -LiteralPath $configPath -Encoding UTF8
    $configuration = Read-TunnelConfiguration -Path $configPath
    Assert-True ($configuration.tunnelId -eq "tunnel_test_123") "L'identifiant configuré n'a pas été conservé."
    Assert-True ($configuration.profile -eq "powershell-recovery") "Le profil configuré n'a pas été conservé."
    $configWithEngine = [ordered]@{
        tunnelId = "tunnel_test_123"
        profile = "powershell-recovery"
        powerShellExecutable = $powerShellExecutable
    }
    $configWithEngine | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
    $configurationWithEngine = Read-TunnelConfiguration -Path $configPath
    $selectedEngine = Resolve-PowerShellMcpExecutable -Configuration $configurationWithEngine
    $env:POWERSHELL_MCP_EXECUTABLE = $selectedEngine
    Assert-True ($selectedEngine -eq [IO.Path]::GetFullPath($powerShellExecutable)) "Le moteur explicitement configuré n'a pas été sélectionné."
    Assert-True ($env:POWERSHELL_MCP_EXECUTABLE -eq $selectedEngine) "Le chemin du moteur n'a pas été transmis au serveur MCP."
    $missingEngineRejected = $false
    try {
        Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{ powerShellExecutable = (Join-Path $temporaryRoot "missing-pwsh.exe") }) | Out-Null
    }
    catch {
        $missingEngineRejected = $true
    }
    Assert-True $missingEngineRejected "Un moteur configuré mais absent a été remplacé silencieusement."
    $nonPowerShellEngineRejected = $false
    try {
        Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{ powerShellExecutable = (Join-Path $env:SystemRoot "System32\where.exe") }) | Out-Null
    }
    catch {
        $nonPowerShellEngineRejected = $true
    }
    Assert-True $nonPowerShellEngineRejected "Un exécutable qui n'est pas PowerShell a été accepté comme moteur MCP."
    $untrustedEngineDirectory = Join-Path $temporaryRoot "untrusted"
    New-Item -ItemType Directory -Path $untrustedEngineDirectory | Out-Null
    $untrustedEnginePath = Join-Path $untrustedEngineDirectory "pwsh.exe"
    [IO.File]::WriteAllText($untrustedEnginePath, "not a signed PowerShell executable")
    $unsignedEngineRejected = $false
    try {
        Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{ powerShellExecutable = $untrustedEnginePath }) | Out-Null
    }
    catch {
        $unsignedEngineRejected = $true
    }
    Assert-True $unsignedEngineRejected "Un exécutable non signé a été accepté comme moteur PowerShell."
    $legacyConfiguration = [pscustomobject]@{ tunnelId = "tunnel_test_123"; profile = "powershell-recovery" }
    $legacyEngine = Resolve-PowerShellMcpExecutable -Configuration $legacyConfiguration
    $expectedLegacyEngine = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    Assert-True ($legacyEngine -eq [IO.Path]::GetFullPath($expectedLegacyEngine)) "Une ancienne configuration n'utilise pas explicitement Windows PowerShell 5.1."
    $selectedEngine = Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{ powerShellExecutable = $powerShellExecutable })
    $env:POWERSHELL_MCP_EXECUTABLE = $selectedEngine
    Assert-True ($selectedEngine -eq [IO.Path]::GetFullPath($powerShellExecutable)) "Le moteur du test n'a pas été rétabli après le test de compatibilité historique."
    '{"tunnelId":"invalid","profile":"wrong"}' | Set-Content -LiteralPath $configPath -Encoding UTF8
    $invalidConfigurationRejected = $false
    try { Read-TunnelConfiguration -Path $configPath | Out-Null }
    catch { $invalidConfigurationRejected = $true }
    Assert-True $invalidConfigurationRejected "Une configuration invalide a été acceptée."

    $nodePath = (Get-Command node.exe -ErrorAction Stop).Source
    $fakeClientPath = Join-Path $PSScriptRoot "..\fixtures\fake-tunnel-client.mjs"
    $logPath = Join-Path $temporaryRoot "tunnel-arguments.jsonl"
    $env:FAKE_TUNNEL_LOG = $logPath
    $env:CONTROL_PLANE_API_KEY = "ci-only-not-a-real-key"
    $env:CONTROL_PLANE_TUNNEL_ID = "tunnel_test_123"
    $env:FAKE_TUNNEL_EXIT_CODE = "0"

    $mcpCommand = Get-McpCommandLine -NodePath "C:\Program Files\Node\node.exe" -ServerPath "C:\Users\Test User\PowerShell MCP\src\server.mjs"
    Assert-True ($mcpCommand -eq '"C:/Program Files/Node/node.exe" "C:/Users/Test User/PowerShell MCP/src/server.mjs"') "La commande stdio ne normalise pas correctement les chemins avec espaces."
    $initArguments = @(
        $fakeClientPath, "init", "--sample", "sample_mcp_stdio_local",
        "--profile", "powershell-recovery", "--tunnel-id", $env:CONTROL_PLANE_TUNNEL_ID,
        "--mcp-command", $mcpCommand, "--control-plane-api-key-ref", "env:CONTROL_PLANE_API_KEY", "--force"
    )
    $initExitCode = Invoke-TunnelClient -CommandPath $nodePath -Arguments $initArguments
    Assert-True ($initExitCode -eq 0) "La simulation de tunnel-client init a échoué."
    $doctorExitCode = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "doctor", "--profile", "powershell-recovery", "--explain")
    Assert-True ($doctorExitCode -eq 0) "La simulation de tunnel-client doctor a échoué."
    $runExitCode = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "run", "--profile", "powershell-recovery", "--log.level=info", "--log.format=struct-text")
    Assert-True ($runExitCode -eq 0) "La simulation de tunnel-client run a échoué."

    $records = @(Get-Content -LiteralPath $logPath | ForEach-Object { ConvertFrom-Json $_ })
    Assert-True ($records.Count -eq 3) "Le faux client n'a pas reçu les trois commandes attendues."
    Assert-True ($records[0].args[0] -eq "init") "Le premier argument réellement reçu n'est pas init."
    $mcpArgumentIndex = [Array]::IndexOf([string[]]$records[0].args, "--mcp-command")
    $actualMcpCommand = [string]$records[0].args[$mcpArgumentIndex + 1]
    Assert-True ($actualMcpCommand -ceq $mcpCommand) ("Commande MCP altérée. Attendu: " + $mcpCommand + " ; reçu: " + $actualMcpCommand + " ; arguments: " + (ConvertTo-Json -InputObject $records[0].args -Compress))
    Assert-True ($records[0].args -notcontains $env:CONTROL_PLANE_API_KEY) "La clé runtime a été transmise dans les arguments."
    Assert-True ($records[0].hasRuntimeKey) "La variable runtime de test n'a pas été héritée par le client."
    Assert-True ($records[0].tunnelId -eq "tunnel_test_123") "L'identifiant de tunnel n'a pas été transmis dans l'environnement."

    $env:FAKE_TUNNEL_EXIT_CODE = "17"
    $initFailure = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "init", "--force")
    Assert-True ($initFailure -eq 17) "Le code d'erreur de init a été masqué."
    $env:FAKE_TUNNEL_EXIT_CODE = "23"
    $doctorFailure = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "doctor", "--profile", "powershell-recovery")
    Assert-True ($doctorFailure -eq 23) "Le code d'erreur de doctor a été masqué."
    $env:FAKE_TUNNEL_EXIT_CODE = "31"
    $runFailure = Invoke-TunnelClient -CommandPath $nodePath -Arguments @($fakeClientPath, "run", "--profile", "powershell-recovery")
    Assert-True ($runFailure -eq 31) "Le code d'erreur de run a été masqué."
    $missingClientRejected = $false
    try { Invoke-TunnelClient -CommandPath (Join-Path $temporaryRoot "missing-tunnel-client.exe") -Arguments @("doctor") | Out-Null }
    catch { $missingClientRejected = $true }
    Assert-True $missingClientRejected "Un exécutable tunnel absent n'a pas produit d'erreur."

    Remove-Item Env:FAKE_TUNNEL_LOG, Env:FAKE_TUNNEL_EXIT_CODE, Env:CONTROL_PLANE_API_KEY, Env:CONTROL_PLANE_TUNNEL_ID -ErrorAction SilentlyContinue
    Write-Output "Tests d'intégration Windows : saisie masquée, verrou exclusif, terminaison d'arbre, DPAPI, configuration, arguments réels et erreurs tunnel-client validés."
}
finally {
    Remove-Item Env:FAKE_TUNNEL_LOG, Env:FAKE_TUNNEL_EXIT_CODE, Env:CONTROL_PLANE_API_KEY, Env:CONTROL_PLANE_TUNNEL_ID -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}
