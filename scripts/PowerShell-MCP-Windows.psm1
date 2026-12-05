function Read-MaskedInput {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [switch]$AsSecureString,
        [scriptblock]$ReadKey = { [Console]::ReadKey($true) },
        [scriptblock]$WriteText = { param([string]$Text) [Console]::Write($Text) }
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
    try {
        [Runtime.InteropServices.Marshal]::Copy($pointer, $plainBytes, 0, $plainBytes.Length)
        $protectedBytes = [Security.Cryptography.ProtectedData]::Protect(
            $plainBytes,
            $null,
            [Security.Cryptography.DataProtectionScope]::CurrentUser
        )
        [IO.File]::WriteAllText($Path, [Convert]::ToBase64String($protectedBytes), [Text.Encoding]::ASCII)
    }
    finally {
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

function Get-McpCommandLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$NodePath,
        [Parameter(Mandatory)][string]$ServerPath
    )
    return '"' + $NodePath.Replace("\", "/") + '" "' + $ServerPath.Replace("\", "/") + '"'
}

function Invoke-TunnelClient {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CommandPath,
        [Parameter(Mandatory)][string[]]$Arguments
    )
    & $CommandPath @Arguments
    return $LASTEXITCODE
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

Export-ModuleMember -Function Read-MaskedInput, Protect-LocalSecret, Unprotect-LocalSecret, Read-TunnelConfiguration, Get-McpCommandLine, Invoke-TunnelClient, Get-FileSha256, Assert-FileSha256
