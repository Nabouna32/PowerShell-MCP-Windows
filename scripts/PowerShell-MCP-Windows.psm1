function Read-MaskedInput {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [switch]$AsSecureString,
        [scriptblock]$ReadKey = { [Console]::ReadKey($true) },
        [scriptblock]$WriteText = { param([string]$Text) $Host.UI.Write($Text) }
    )

    & $WriteText $Prompt
    $length = 0
    if ($AsSecureString) {
        $value = [Security.SecureString]::new()
    }
    else {
        $value = [Text.StringBuilder]::new()
    }

    while ($true) {
        $keyInfo = & $ReadKey
        if ($keyInfo.Key -eq [ConsoleKey]::Enter) {
            & $WriteText ([Environment]::NewLine)
            break
        }
        if ($keyInfo.Key -eq [ConsoleKey]::Backspace) {
            if ($length -gt 0) {
                if ($AsSecureString) {
                    $value.RemoveAt($length - 1)
                }
                else {
                    [void]$value.Remove($length - 1, 1)
                }
                $length--
                & $WriteText "`b `b"
            }
            continue
        }
        if ($keyInfo.KeyChar -ne [char]0 -and -not [char]::IsControl($keyInfo.KeyChar)) {
            if ($AsSecureString) {
                $value.AppendChar($keyInfo.KeyChar)
            }
            else {
                [void]$value.Append($keyInfo.KeyChar)
            }
            $length++
            & $WriteText "*"
        }
    }

    if ($AsSecureString) {
        $value.MakeReadOnly()
        return $value
    }
    return $value.ToString()
}

function Protect-LocalSecret {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Security.SecureString]$SecureValue,
        [Parameter(Mandatory)][string]$Path
    )

    Add-Type -AssemblyName System.Security
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureValue)
    $plainBytes = [byte[]]::new($SecureValue.Length * 2)
    $protectedBytes = $null
    $temporaryPath = $Path + "." + [guid]::NewGuid().ToString("N") + ".tmp"
    try {
        [Runtime.InteropServices.Marshal]::Copy($pointer, $plainBytes, 0, $plainBytes.Length)
        $protectedBytes = [Security.Cryptography.ProtectedData]::Protect(
            $plainBytes,
            $null,
            [Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        [IO.File]::WriteAllText($temporaryPath, [Convert]::ToBase64String($protectedBytes), [Text.Encoding]::ASCII)
        Move-Item -LiteralPath $temporaryPath -Destination $Path -Force
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force
        }
        [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        if ($null -ne $protectedBytes) {
            [Array]::Clear($protectedBytes, 0, $protectedBytes.Length)
        }
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

function Unprotect-LocalSecret {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    Add-Type -AssemblyName System.Security
    $protectedBytes = [Convert]::FromBase64String([IO.File]::ReadAllText($Path).Trim())
    $plainBytes = $null
    try {
        $plainBytes = [Security.Cryptography.ProtectedData]::Unprotect(
            $protectedBytes,
            $null,
            [Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        return [Text.Encoding]::Unicode.GetString($plainBytes)
    }
    finally {
        [Array]::Clear($protectedBytes, 0, $protectedBytes.Length)
        if ($null -ne $plainBytes) {
            [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        }
    }
}

function Read-TunnelConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$ExpectedProfile = "powershell-recovery"
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "La configuration locale est absente : $Path"
    }
    $configuration = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($configuration.tunnelId -notmatch "^tunnel_[A-Za-z0-9_-]+$") {
        throw "L'identifiant de tunnel de la configuration est invalide."
    }
    if ($configuration.profile -ne $ExpectedProfile) {
        throw "Le profil de tunnel configuré est invalide."
    }
    return $configuration
}



function Get-PowerShellMcpWindowsRoot {
    [CmdletBinding()]
    param()
    $root = $env:SystemRoot
    if ([string]::IsNullOrWhiteSpace($root)) { throw "La variable SystemRoot est absente." }
    return [IO.Path]::GetFullPath($root)
}

function Initialize-PowerShellMcpTunnelEnvironment {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RuntimeRoot)
    $profileDirectory = Join-Path $RuntimeRoot "profiles"
    $stateDirectory = Join-Path $RuntimeRoot "state"
    New-Item -ItemType Directory -Force -Path $profileDirectory, $stateDirectory | Out-Null
    if ([string]::IsNullOrWhiteSpace($env:TUNNEL_CLIENT_PROFILE_DIR)) { $env:TUNNEL_CLIENT_PROFILE_DIR = $profileDirectory }
    if ([string]::IsNullOrWhiteSpace($env:TUNNEL_CLIENT_STATE_DIR)) { $env:TUNNEL_CLIENT_STATE_DIR = $stateDirectory }
}

function Resolve-PowerShellMcpNodeRuntime {
    [CmdletBinding()]
    param([string[]]$CandidatePaths)

    if ($PSBoundParameters.ContainsKey("CandidatePaths")) {
        $detectedPaths = $CandidatePaths
    }
    else {
        $nodeCommands = @(Get-Command "node.exe" -CommandType Application -All -ErrorAction SilentlyContinue)
        $detectedPaths = @($nodeCommands | ForEach-Object { $_.Source })
    }

    foreach ($candidatePath in $detectedPaths) {
        if ([string]::IsNullOrWhiteSpace($candidatePath) -or -not (Test-Path -LiteralPath $candidatePath -PathType Leaf)) { continue }
        $nodePath = [IO.Path]::GetFullPath($candidatePath)
        $npmPath = Join-Path (Split-Path -Parent $nodePath) "npm.cmd"
        if (-not (Test-Path -LiteralPath $npmPath -PathType Leaf)) {
            $npmCommands = @(Get-Command "npm.cmd" -CommandType Application -All -ErrorAction SilentlyContinue)
            $npmPath = [string]($npmCommands | Select-Object -First 1 -ExpandProperty Source)
        }
        if ([string]::IsNullOrWhiteSpace($npmPath) -or -not (Test-Path -LiteralPath $npmPath -PathType Leaf)) { continue }
        $versionOutput = (& $nodePath --version).Trim()
        if ($LASTEXITCODE -ne 0 -or $versionOutput -notmatch "^v(?<version>\d+\.\d+\.\d+)$") { continue }
        $version = [version]$Matches.version
        if ($version -lt [version]"22.0.0") { continue }
        return [pscustomobject]@{ NodePath = $nodePath; NpmPath = $npmPath; Version = $versionOutput }
    }

    throw "Node.js 22 ou supérieur avec npm.cmd est introuvable dans PATH. Installez Node.js ou ajoutez son dossier au PATH, puis relancez Setup.cmd."
}

function Resolve-PowerShellMcpExecutable {
    [CmdletBinding()]
    param([string[]]$CandidatePaths)

    $configuredPath = $env:POWERSHELL_MCP_EXECUTABLE
    if (-not [string]::IsNullOrWhiteSpace($configuredPath)) {
        $configuredPath = [Environment]::ExpandEnvironmentVariables($configuredPath.Trim('"'))
        if (Test-Path -LiteralPath $configuredPath -PathType Leaf) {
            return [IO.Path]::GetFullPath($configuredPath)
        }
        $configuredCommand = Get-Command $configuredPath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $configuredCommand -and (Test-Path -LiteralPath $configuredCommand.Source -PathType Leaf)) {
            return [IO.Path]::GetFullPath($configuredCommand.Source)
        }
        throw "POWERSHELL_MCP_EXECUTABLE ne correspond pas à un exécutable PowerShell accessible : $configuredPath"
    }

    if ($PSBoundParameters.ContainsKey("CandidatePaths")) {
        $detectedPaths = $CandidatePaths
    }
    else {
        $currentExecutable = $null
        try { $currentExecutable = [string](Get-Process -Id $PID -ErrorAction Stop).Path } catch { $currentExecutable = $null }
        $detectedPaths = @()
        if (-not [string]::IsNullOrWhiteSpace($currentExecutable)) {
            $currentName = [IO.Path]::GetFileName($currentExecutable)
            if ($currentName -ieq "pwsh.exe" -or $currentName -ieq "powershell.exe") { $detectedPaths += $currentExecutable }
        }
        $commands = @(Get-Command "pwsh.exe", "powershell.exe" -CommandType Application -All -ErrorAction SilentlyContinue)
        $detectedPaths += @($commands | ForEach-Object { $_.Source })
    }

    foreach ($candidatePath in $detectedPaths) {
        if ([string]::IsNullOrWhiteSpace($candidatePath)) { continue }
        try {
            if (Test-Path -LiteralPath $candidatePath -PathType Leaf -ErrorAction Stop) {
                return [IO.Path]::GetFullPath($candidatePath)
            }
        }
        catch {
            Write-Information -MessageData "Candidat PowerShell ignoré : $candidatePath ($($_.Exception.Message))" -InformationAction Continue
        }
    }

    throw "Aucun moteur PowerShell utilisable n'a été trouvé. Ajoutez pwsh.exe ou powershell.exe à PATH, ou définissez POWERSHELL_MCP_EXECUTABLE."
}

function Get-McpCommandLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$NodePath,
        [Parameter(Mandatory)][string]$ServerPath
    )
    return '"' + $NodePath.Replace("\", "/") + '" "' + $ServerPath.Replace("\", "/") + '"'
}

function ConvertTo-WindowsCommandLineArgument {
    [CmdletBinding()]
    param([AllowEmptyString()][Parameter(Mandatory)][string]$Argument)

    $builder = [Text.StringBuilder]::new()
    [void]$builder.Append([char]34)
    $backslashCount = 0
    foreach ($character in $Argument.ToCharArray()) {
        if ([int]$character -eq 92) {
            $backslashCount++
            continue
        }
        if ([int]$character -eq 34) {
            for ($index = 0; $index -lt ($backslashCount * 2 + 1); $index++) {
                [void]$builder.Append([char]92)
            }
            [void]$builder.Append([char]34)
            $backslashCount = 0
            continue
        }
        for ($index = 0; $index -lt $backslashCount; $index++) {
            [void]$builder.Append([char]92)
        }
        $backslashCount = 0
        [void]$builder.Append($character)
    }
    for ($index = 0; $index -lt ($backslashCount * 2); $index++) {
        [void]$builder.Append([char]92)
    }
    [void]$builder.Append([char]34)
    return $builder.ToString()
}

function Stop-PowerShellMcpProcessTree {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([Parameter(Mandatory)][int]$ProcessId)

    if ($PSCmdlet.ShouldProcess("l'arbre de processus $ProcessId", "Arrêter")) {
        if ([string]::IsNullOrWhiteSpace((Get-PowerShellMcpWindowsRoot))) {
            throw "La variable Windows SystemRoot est absente ; l'arbre de processus ne peut pas être arrêté."
        }

        $startInfo = [Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = Join-Path (Get-PowerShellMcpWindowsRoot) "System32\taskkill.exe"
        $startInfo.Arguments = "/PID $ProcessId /T /F"
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true

        $killer = [Diagnostics.Process]::new()
        $killer.StartInfo = $startInfo
        try {
            if (-not $killer.Start()) {
                throw "taskkill.exe n'a pas pu démarrer."
            }
            $standardOutputTask = $killer.StandardOutput.ReadToEndAsync()
            $standardErrorTask = $killer.StandardError.ReadToEndAsync()
            if (-not $killer.WaitForExit(5000)) {
                $killer.Kill()
                if (-not $killer.WaitForExit(1000)) {
                    throw "taskkill.exe n'a pas pu être arrêté après son délai maximal."
                }
                throw "taskkill.exe n'a pas répondu dans le délai de cinq secondes."
            }
            $standardOutput = $standardOutputTask.GetAwaiter().GetResult()
            $standardError = $standardErrorTask.GetAwaiter().GetResult()
            if ($killer.ExitCode -ne 0) {
                $detail = ($standardError + " " + $standardOutput).Trim()
                throw "taskkill.exe n'a pas confirmé l'arrêt de l'arbre de processus $ProcessId. Code : $($killer.ExitCode). Détail : $detail"
            }
        }
        finally {
            $killer.Dispose()
        }
    }
}

function Invoke-TunnelClient {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CommandPath,
        [Parameter(Mandatory)][string[]]$Arguments
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $CommandPath
    $startInfo.Arguments = (@($Arguments | ForEach-Object { ConvertTo-WindowsCommandLineArgument -Argument $_ }) -join " ")
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $false

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $started = $false
    try {
        if (-not $process.Start()) {
            throw "Le processus tunnel-client n'a pas pu démarrer."
        }
        $started = $true
        $process.WaitForExit()
        return $process.ExitCode
    }
    finally {
        try {
            if ($started -and -not $process.WaitForExit(0)) {
                Stop-PowerShellMcpProcessTree -ProcessId $process.Id -Confirm:$false -WhatIf:$false
                if (-not $process.WaitForExit(5000)) {
                    throw "Le processus tunnel-client n'a pas terminé après la demande d'arrêt."
                }
            }
        }
        finally {
            $process.Dispose()
        }
    }
}

function Get-FileSha256 {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $algorithm = [Security.Cryptography.SHA256]::Create()
    try {
        $stream = [IO.File]::OpenRead($Path)
        try {
            $hashBytes = $algorithm.ComputeHash($stream)
            return [BitConverter]::ToString($hashBytes).Replace("-", "").ToLowerInvariant()
        }
        finally {
            $stream.Dispose()
        }
    }
    finally {
        $algorithm.Dispose()
    }
}

function Assert-FileSha256 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$ExpectedDigest
    )

    $expected = $ExpectedDigest -replace "^sha256:", ""
    $actual = Get-FileSha256 -Path $Path
    if ($actual -ne $expected.ToLowerInvariant()) {
        throw "La vérification SHA-256 du fichier a échoué."
    }
    return $actual
}

function Enter-PowerShellMcpRuntimeLock {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $parentDirectory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }

    try {
        return [IO.File]::Open(
            $Path,
            [IO.FileMode]::OpenOrCreate,
            [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None
        )
    }
    catch [IO.IOException] {
        throw "Le verrou exclusif '$Path' ne peut pas être acquis. Une autre installation ou instance de tunnel peut déjà être active. Détail : $($_.Exception.Message)"
    }
}

function Exit-PowerShellMcpRuntimeLock {
    [CmdletBinding()]
    param([Parameter(Mandatory)][IO.FileStream]$Lock)

    $Lock.Dispose()
}

Export-ModuleMember -Function Get-PowerShellMcpWindowsRoot, Enter-PowerShellMcpRuntimeLock, Exit-PowerShellMcpRuntimeLock, Stop-PowerShellMcpProcessTree, Protect-LocalSecret, Unprotect-LocalSecret, Read-TunnelConfiguration, Resolve-PowerShellMcpNodeRuntime, Initialize-PowerShellMcpTunnelEnvironment, Resolve-PowerShellMcpExecutable, Get-McpCommandLine, ConvertTo-WindowsCommandLineArgument, Invoke-TunnelClient, Get-FileSha256, Assert-FileSha256
