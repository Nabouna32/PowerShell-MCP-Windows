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

function Assert-MicrosoftPowerShellExecutable {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not [IO.Path]::IsPathRooted($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Le binaire PowerShell doit exister à un chemin absolu : $Path"
    }

    $signature = Get-AuthenticodeSignature -FilePath $Path
    if ($signature.Status -ne "Valid" -or $null -eq $signature.SignerCertificate -or $signature.SignerCertificate.Subject -notlike "*Microsoft Corporation*") {
        throw "Le binaire PowerShell $Path ne possède pas une signature Microsoft valide."
    }

    return [IO.Path]::GetFullPath($Path)
}

function Get-PowerShellMcpVersionStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$VersionOutput)

    $normalizedOutput = $VersionOutput.Trim()
    if ($normalizedOutput -notmatch "^PowerShell (?<major>\\d+)\\.(?<minor>\\d+)\\.(?<patch>\\d+)(?<prerelease>-[0-9A-Za-z.-]+)?$") {
        return $null
    }

    $version = [version]::new([int]$Matches.major, [int]$Matches.minor, [int]$Matches.patch)
    if ($version.Major -lt 7) {
        return $null
    }

    return [pscustomobject]@{
        Version = $normalizedOutput.Substring("PowerShell ".Length)
        CoreVersion = $version
        IsPrerelease = -not [string]::IsNullOrWhiteSpace($Matches.prerelease)
        IsTested = $normalizedOutput -in @("PowerShell 7.0.0", "PowerShell 7.6.6", "PowerShell 7.7.0")
    }
}

function Select-PowerShellMcpVersion {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Candidates)

    $orderedCandidates = @($Candidates | Sort-Object -Property @{ Expression = { $_.VersionStatus.CoreVersion }; Descending = $true }, @{ Expression = { $_.VersionStatus.IsPrerelease }; Descending = $false }, @{ Expression = { [regex]::Replace($_.VersionStatus.Version, "\\d+", { param($match) $match.Value.PadLeft(10, "0") }) }; Descending = $true })
    return $orderedCandidates[0]
}

function Get-PowerShellMcpCandidatePaths {
    [CmdletBinding()]
    param()

    $candidatePaths = @()
    $pathCommands = @(Get-Command "pwsh.exe" -CommandType Application -All -ErrorAction SilentlyContinue)
    foreach ($pathCommand in $pathCommands) {
        $candidatePaths += [IO.Path]::GetFullPath($pathCommand.Source)
    }

    $installationRoots = @()
    if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
        $installationRoots += (Join-Path $env:ProgramFiles "PowerShell")
    }
    if (-not [string]::IsNullOrWhiteSpace(${env:ProgramFiles(x86)})) {
        $installationRoots += (Join-Path ${env:ProgramFiles(x86)} "PowerShell")
    }
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        $installationRoots += (Join-Path $env:LOCALAPPDATA "Programs\\PowerShell")
        $installationRoots += (Join-Path $env:LOCALAPPDATA "PowerShell-MCP-Windows\\powershell")
    }

    foreach ($root in $installationRoots) {
        if (Test-Path -LiteralPath $root -PathType Container) {
            $candidatePaths += (Join-Path $root "pwsh.exe")
            $versionDirectories = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction Stop)
            foreach ($directory in $versionDirectories) {
                $candidatePaths += (Join-Path $directory.FullName "pwsh.exe")
            }
        }
    }

    $appPathKeys = @(
        "HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\pwsh.exe",
        "HKLM:\\SOFTWARE\\WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\App Paths\\pwsh.exe",
        "HKCU:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\pwsh.exe"
    )
    foreach ($key in $appPathKeys) {
        if (Test-Path -LiteralPath $key) {
            $registeredPath = (Get-Item -LiteralPath $key).GetValue("")
            if (-not [string]::IsNullOrWhiteSpace($registeredPath)) {
                $candidatePaths += [IO.Path]::GetFullPath([string]$registeredPath)
            }
        }
    }

    return @($candidatePaths | Select-Object -Unique)
}

function Resolve-PowerShellMcpExecutable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][psobject]$Configuration,
        [string[]]$CandidatePaths
    )

    if ($null -eq $Configuration) {
        throw "La configuration du tunnel est absente."
    }

    $validCandidates = @()
    if ($PSBoundParameters.ContainsKey("CandidatePaths")) {
        $detectedCandidatePaths = $CandidatePaths
    }
    else {
        $detectedCandidatePaths = Get-PowerShellMcpCandidatePaths
    }

    foreach ($candidatePath in $detectedCandidatePaths) {
        if (-not (Test-Path -LiteralPath $candidatePath -PathType Leaf)) {
            continue
        }

        $signature = Get-AuthenticodeSignature -FilePath $candidatePath
        if ($signature.Status -ne "Valid" -or $null -eq $signature.SignerCertificate -or $signature.SignerCertificate.Subject -notlike "*Microsoft Corporation*") {
            Write-Information -MessageData "PowerShell détecté à $candidatePath ignoré : signature Microsoft absente ou invalide." -InformationAction Continue
            continue
        }

        $executable = Assert-MicrosoftPowerShellExecutable -Path $candidatePath
        $versionOutput = (& $executable --version).Trim()
        if ($LASTEXITCODE -ne 0) {
            Write-Information -MessageData "PowerShell détecté à $candidatePath ignoré : impossible de lire sa version." -InformationAction Continue
            continue
        }

        $versionStatus = Get-PowerShellMcpVersionStatus -VersionOutput $versionOutput
        if ($null -eq $versionStatus) {
            Write-Information -MessageData "PowerShell détecté à $candidatePath ignoré : version antérieure à 7.0.0 ou format non reconnu." -InformationAction Continue
            continue
        }

        $validCandidates += [pscustomobject]@{
            Source = $executable
            VersionStatus = $versionStatus
        }
    }

    if ($validCandidates.Count -gt 0) {
        $selectedCandidate = Select-PowerShellMcpVersion -Candidates $validCandidates
        if ($selectedCandidate.VersionStatus.IsPrerelease) {
            Write-Information -MessageData "Préversion PowerShell $($selectedCandidate.VersionStatus.Version) sélectionnée. Elle peut contenir des régressions." -InformationAction Continue
        }
        else {
            Write-Information -MessageData "PowerShell $($selectedCandidate.VersionStatus.Version) sélectionné." -InformationAction Continue
        }
        return [IO.Path]::GetFullPath($selectedCandidate.Source)
    }

    if ([string]::IsNullOrWhiteSpace($env:SystemRoot)) {
        throw "Aucune installation PowerShell 7 compatible n'a été détectée et SystemRoot est absent."
    }

    $windowsPowerShellExecutable = Join-Path $env:SystemRoot "System32\\WindowsPowerShell\\v1.0\\powershell.exe"
    $legacyExecutable = Assert-MicrosoftPowerShellExecutable -Path $windowsPowerShellExecutable
    $legacyVersion = (& $legacyExecutable -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
    if ($LASTEXITCODE -ne 0 -or $legacyVersion -notmatch "^5\\.1\\.") {
        throw "Aucun PowerShell 7 compatible n'a été détecté et Windows PowerShell 5.1 n'a pas pu être validé."
    }

    Write-Information -MessageData "Aucun PowerShell 7 compatible détecté. Windows PowerShell 5.1 sera utilisé." -InformationAction Continue
    return $legacyExecutable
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
        if ([string]::IsNullOrWhiteSpace($env:SystemRoot)) {
            throw "La variable Windows SystemRoot est absente ; l'arbre de processus ne peut pas être arrêté."
        }

        $startInfo = [Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = Join-Path $env:SystemRoot "System32\taskkill.exe"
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

Export-ModuleMember -Function Enter-PowerShellMcpRuntimeLock, Exit-PowerShellMcpRuntimeLock, Stop-PowerShellMcpProcessTree, Read-MaskedInput, Protect-LocalSecret, Unprotect-LocalSecret, Read-TunnelConfiguration, Assert-MicrosoftPowerShellExecutable, Get-PowerShellMcpVersionStatus, Select-PowerShellMcpVersion, Get-PowerShellMcpCandidatePaths, Resolve-PowerShellMcpExecutable, Get-McpCommandLine, ConvertTo-WindowsCommandLineArgument, Invoke-TunnelClient, Get-FileSha256, Assert-FileSha256
