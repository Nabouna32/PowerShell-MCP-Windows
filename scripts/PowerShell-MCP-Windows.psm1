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



function Get-PowerShellMcpProgramFilesRoot {
    [CmdletBinding()]
    param()
    $root = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    if ([string]::IsNullOrWhiteSpace($root)) { throw "Le chemin système Program Files est introuvable." }
    return [IO.Path]::GetFullPath($root)
}

function Get-PowerShellMcpProgramFilesRootCollection {
    [CmdletBinding()]
    param()
    $roots = @([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles), [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86))
    $roots = @($roots | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { [IO.Path]::GetFullPath($_) } | Select-Object -Unique)
    if ($roots.Count -eq 0) { throw "Aucun répertoire système Program Files n'a été trouvé." }
    return $roots
}

function Get-PowerShellMcpWindowsRoot {
    [CmdletBinding()]
    param()
    $root = [Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
    if ([string]::IsNullOrWhiteSpace($root)) { throw "Le répertoire Windows système est introuvable." }
    return [IO.Path]::GetFullPath($root)
}

function Test-PowerShellMcpPathWithinRoot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$AllowedRoots)

    $fullPath = [IO.Path]::GetFullPath($Path)
    foreach ($root in $AllowedRoots) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        $fullRoot = [IO.Path]::GetFullPath($root).TrimEnd([IO.Path]::DirectorySeparatorChar)
        if ($fullPath.Equals($fullRoot, [StringComparison]::OrdinalIgnoreCase) -or
            $fullPath.StartsWith($fullRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Assert-PowerShellMcpTrustedPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$AllowedRoots)

    $fullPath = [IO.Path]::GetFullPath($Path)
    if (-not (Test-Path -LiteralPath $fullPath)) { throw "Le chemin protégé est absent : $fullPath" }

    $matchedRoot = $null
    foreach ($root in $AllowedRoots) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        $fullRoot = [IO.Path]::GetFullPath($root).TrimEnd([IO.Path]::DirectorySeparatorChar)
        if ($fullPath.Equals($fullRoot, [StringComparison]::OrdinalIgnoreCase) -or
            $fullPath.StartsWith($fullRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            $matchedRoot = $fullRoot
            break
        }
    }
    if ($null -eq $matchedRoot) { throw "Le chemin $fullPath ne se trouve dans aucun emplacement système autorisé." }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $writableSids = @($identity.User.Value)
    $writableNames = @($identity.User.Value)
    try {
        $writableNames += $identity.User.Translate([Security.Principal.NTAccount]).Value
    }
    catch {
        $writableNames += $identity.User.Value
    }
    foreach ($group in $identity.Groups) {
        $writableSids += $group.Value
        try {
            $writableNames += $group.Translate([Security.Principal.NTAccount]).Value
        }
        catch {
            $writableNames += $group.Value
        }
    }
    $wellKnownWritableIdentities = @{
        "S-1-1-0" = "Everyone"
        "S-1-5-11" = "NT AUTHORITY\Authenticated Users"
        "S-1-5-4" = "NT AUTHORITY\INTERACTIVE"
        "S-1-5-2" = "NT AUTHORITY\NETWORK"
        "S-1-5-7" = "NT AUTHORITY\ANONYMOUS LOGON"
    }
    $writableSids += @($wellKnownWritableIdentities.Keys)
    $writableNames += @($wellKnownWritableIdentities.Values)
    $writableSids = @($writableSids | Where-Object { $_ -notin @("S-1-5-18", "S-1-5-32-544") } | Select-Object -Unique)
    $writableNames = @($writableNames | Where-Object { $_ -notin @("NT AUTHORITY\SYSTEM", "BUILTIN\Administrators") } | Select-Object -Unique)
    $writeRights = [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership

    $currentPath = $fullPath
    while ($true) {
        $item = Get-Item -LiteralPath $currentPath -Force -ErrorAction Stop
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Le chemin protégé contient un lien ou point de réanalyse non accepté : $currentPath"
        }
        $acl = Get-Acl -LiteralPath $currentPath -ErrorAction Stop
        $ownerSid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        if ($ownerSid -in $writableSids) {
            throw "Le chemin protégé appartient au compte courant ou à l'un de ses groupes : $currentPath."
        }
        foreach ($rule in $acl.Access) {
            $ruleIdentity = $rule.IdentityReference.Value
            if ($rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and
                ($ruleIdentity -in $writableSids -or $ruleIdentity -in $writableNames) -and
                ($rule.FileSystemRights -band $writeRights) -ne 0) {
                throw "Le chemin protégé est modifiable par le compte courant ou l'un de ses groupes : $currentPath ($($rule.IdentityReference))."
            }
        }
        if ($currentPath.Equals($matchedRoot, [StringComparison]::OrdinalIgnoreCase)) { break }
        $parentPath = Split-Path -Parent $currentPath
        if ([string]::IsNullOrWhiteSpace($parentPath) -or
            -not (Test-PowerShellMcpPathWithinRoot -Path $parentPath -AllowedRoots @($matchedRoot))) {
            throw "Impossible de vérifier toute la chaîne de répertoires protégés pour $fullPath."
        }
        $currentPath = $parentPath
    }
    return $fullPath
}

function Assert-PowerShellMcpTrustedExecutable {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$AllowedRoots)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "L'exécutable attendu est absent : $Path" }
    return Assert-PowerShellMcpTrustedPath -Path $Path -AllowedRoots $AllowedRoots
}


function Assert-PowerShellMcpTrustedTree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string[]]$AllowedRoots
    )

    $rootPath = Assert-PowerShellMcpTrustedPath -Path $Path -AllowedRoots $AllowedRoots
    $pendingPaths = New-Object 'System.Collections.Generic.Stack[string]'
    $pendingPaths.Push($rootPath)
    while ($pendingPaths.Count -gt 0) {
        $currentPath = $pendingPaths.Pop()
        foreach ($child in @(Get-ChildItem -LiteralPath $currentPath -Force -ErrorAction Stop)) {
            $childPath = Assert-PowerShellMcpTrustedPath -Path $child.FullName -AllowedRoots $AllowedRoots
            if ($child.PSIsContainer) {
                $pendingPaths.Push($childPath)
            }
        }
    }
    return $rootPath
}

function Protect-PowerShellMcpRuntime {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $windowsRoot = Get-PowerShellMcpWindowsRoot
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw "La protection du runtime exige un processus administrateur."
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Le dossier du runtime à protéger est absent : $Path" }
    $icaclsPath = Join-Path $windowsRoot "System32\icacls.exe"
    if (-not (Test-Path -LiteralPath $icaclsPath -PathType Leaf)) { throw "icacls.exe est absent ; impossible de protéger le runtime." }

    & $icaclsPath $Path "/setowner" "*S-1-5-32-544" "/T" "/C" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "La définition du propriétaire Administrateurs a échoué pour le runtime (code $LASTEXITCODE)." }
    & $icaclsPath $Path "/reset" "/T" "/C" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "La remise à zéro des permissions du runtime a échoué (code $LASTEXITCODE)." }
    & $icaclsPath $Path "/inheritance:r" "/grant:r" "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-32-545:(OI)(CI)RX" "/T" "/C" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "L'application des permissions protégées du runtime a échoué (code $LASTEXITCODE)." }
}



function Initialize-PowerShellMcpTunnelEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RuntimeRoot,
        [switch]$Portable
    )

    $profileDirectory = Join-Path $RuntimeRoot "profiles"
    $stateDirectory = Join-Path $RuntimeRoot "state"
    foreach ($directory in @($profileDirectory, $stateDirectory)) {
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
            throw "Un dossier de données du tunnel est absent : $directory"
        }
        if (-not $Portable) {
            Assert-PowerShellMcpTrustedPath -Path $directory -AllowedRoots @($RuntimeRoot) | Out-Null
        }
    }

    foreach ($name in @("TUNNEL_CLIENT_CONFIG", "TUNNEL_CLIENT_PROFILE", "TUNNEL_CLIENT_PROFILE_FILE")) {
        if (Test-Path -LiteralPath ("Env:" + $name)) {
            Remove-Item -LiteralPath ("Env:" + $name) -ErrorAction Stop
        }
    }
    $env:TUNNEL_CLIENT_PROFILE_DIR = $profileDirectory
    $env:TUNNEL_CLIENT_STATE_DIR = $stateDirectory
}

function Initialize-PowerShellMcpNodeEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$NodeDirectory,
        [Parameter(Mandatory)][string]$RuntimeRoot,
        [switch]$Portable
    )

    Assert-PowerShellMcpTrustedPath -Path $NodeDirectory -AllowedRoots (Get-PowerShellMcpProgramFilesRootCollection) | Out-Null
    if (-not $Portable) {
        Assert-PowerShellMcpTrustedPath -Path $RuntimeRoot -AllowedRoots @((Get-PowerShellMcpProgramFilesRoot)) | Out-Null
    }
    $windowsRoot = Get-PowerShellMcpWindowsRoot
    $system32Path = Join-Path $windowsRoot "System32"
    $commandProcessor = Join-Path $system32Path "cmd.exe"
    Assert-PowerShellMcpTrustedExecutable -Path $commandProcessor -AllowedRoots @($windowsRoot) | Out-Null
    $temporaryDirectory = Join-Path $RuntimeRoot "temp"
    if (-not (Test-Path -LiteralPath $temporaryDirectory -PathType Container)) {
        throw "Le dossier temporaire du runtime est absent : $temporaryDirectory"
    }
    if (-not $Portable) {
        Assert-PowerShellMcpTrustedPath -Path $temporaryDirectory -AllowedRoots @($RuntimeRoot) | Out-Null
    }

    $powerShellDirectory = Join-Path $system32Path "WindowsPowerShell\v1.0"
    Assert-PowerShellMcpTrustedPath -Path $powerShellDirectory -AllowedRoots @($windowsRoot) | Out-Null
    $env:PATH = [string]::Join(";", @($NodeDirectory, $system32Path, $powerShellDirectory, $windowsRoot))
    $env:TEMP = $temporaryDirectory
    $env:TMP = $temporaryDirectory
    $env:COMSPEC = $commandProcessor
    $env:PATHEXT = ".COM;.EXE;.BAT;.CMD"
    $environmentVariables = @(Get-ChildItem Env: | Where-Object { $_.Name -match "^(NODE_|NPM_CONFIG_)" -or $_.Name -in @("SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_CA_BUNDLE", "REQUESTS_CA_BUNDLE", "GIT_SSL_CAINFO", "GIT_SSL_NO_VERIFY") })
    foreach ($environmentVariable in $environmentVariables) {
        Remove-Item -LiteralPath ("Env:" + $environmentVariable.Name) -ErrorAction Stop
    }
    $env:NODE_TLS_REJECT_UNAUTHORIZED = "1"
}

function Install-PowerShellMcpRuntime {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SourceRoot, [Parameter(Mandatory)][string]$RuntimeRoot)

    foreach ($relativePath in @("package.json", "package-lock.json", "scripts\component-versions.json", "Setup.cmd", "Start.cmd")) {
        $sourcePath = Join-Path $SourceRoot $relativePath
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { throw "Un fichier nécessaire à l'installation protégée est absent : $sourcePath" }
    }
    foreach ($relativePath in @("src", "scripts")) {
        if (-not (Test-Path -LiteralPath (Join-Path $SourceRoot $relativePath) -PathType Container)) {
            throw "Un dossier nécessaire à l'installation protégée est absent : $(Join-Path $SourceRoot $relativePath)"
        }
    }

    New-Item -ItemType Directory -Path $RuntimeRoot -Force | Out-Null
    Protect-PowerShellMcpRuntime -Path $RuntimeRoot
    $appRoot = Join-Path $RuntimeRoot "app"
    $runtimeScripts = Join-Path $RuntimeRoot "scripts"
    $profileDirectory = Join-Path $RuntimeRoot "profiles"
    $stateDirectory = Join-Path $RuntimeRoot "state"
    New-Item -ItemType Directory -Path $appRoot, $runtimeScripts, (Join-Path $RuntimeRoot "bin"), $profileDirectory, $stateDirectory, (Join-Path $RuntimeRoot "temp") -Force | Out-Null
    foreach ($relativePath in @("package.json", "package-lock.json")) {
        Copy-Item -LiteralPath (Join-Path $SourceRoot $relativePath) -Destination $appRoot -Force
    }
    $sourceSrc = Join-Path $SourceRoot "src"
    $destinationSrc = Join-Path $appRoot "src"
    New-Item -ItemType Directory -Path $destinationSrc -Force | Out-Null
    Copy-Item -Path (Join-Path $sourceSrc "*") -Destination $destinationSrc -Recurse -Force
    foreach ($relativePath in @("Setup-PowerShell-MCP.ps1", "Start-PowerShell-MCP.ps1", "PowerShell-MCP-Windows.psm1", "PowerShell-MCP-Presentation.psm1", "Update-PowerShell-MCP.ps1", "component-versions.json")) {
        Copy-Item -LiteralPath (Join-Path $SourceRoot "scripts\$relativePath") -Destination $runtimeScripts -Force
    }
    foreach ($relativePath in @("Setup.cmd", "Start.cmd")) {
        Copy-Item -LiteralPath (Join-Path $SourceRoot $relativePath) -Destination $RuntimeRoot -Force
    }
    Protect-PowerShellMcpRuntime -Path $RuntimeRoot
    Assert-PowerShellMcpTrustedPath -Path $RuntimeRoot -AllowedRoots @((Get-PowerShellMcpProgramFilesRoot)) | Out-Null
    Assert-PowerShellMcpTrustedPath -Path $appRoot -AllowedRoots @($RuntimeRoot) | Out-Null
    return $appRoot
}

function Resolve-PowerShellMcpNodeRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RuntimeRoot,
        [string[]]$CandidatePaths,
        [switch]$Portable
    )

    $programFilesRoots = Get-PowerShellMcpProgramFilesRootCollection
    if ($PSBoundParameters.ContainsKey("CandidatePaths")) {
        $detectedPaths = $CandidatePaths
    }
    else {
        $nodeCommands = @(Get-Command "node.exe" -CommandType Application -All -ErrorAction Stop)
        $detectedPaths = @($nodeCommands | ForEach-Object { $_.Source })
    }
    foreach ($candidatePath in $detectedPaths) {
        if (-not (Test-PowerShellMcpPathWithinRoot -Path $candidatePath -AllowedRoots $programFilesRoots)) {
            Write-Information -MessageData "Node.js détecté à $candidatePath ignoré : l'installation n'est pas située sous Program Files." -InformationAction Continue
            continue
        }
        $nodePath = Assert-PowerShellMcpTrustedExecutable -Path $candidatePath -AllowedRoots $programFilesRoots
        $npmPath = Join-Path (Split-Path -Parent $nodePath) "npm.cmd"
        if (-not (Test-Path -LiteralPath $npmPath -PathType Leaf)) { throw "npm.cmd est absent du dossier du Node.js protégé : $npmPath" }
        Assert-PowerShellMcpTrustedExecutable -Path $npmPath -AllowedRoots $programFilesRoots | Out-Null
        Initialize-PowerShellMcpNodeEnvironment -NodeDirectory (Split-Path -Parent $nodePath) -RuntimeRoot $RuntimeRoot -Portable:$Portable
        $versionOutput = (& $nodePath --version).Trim()
        if ($LASTEXITCODE -ne 0 -or $versionOutput -notmatch "^v(?<version>\d+\.\d+\.\d+)$") {
            throw "La version du Node.js protégé n'a pas pu être vérifiée : $nodePath"
        }
        $version = [version]$Matches.version
        if ($version -lt [version]"22.0.0") { throw "Node.js 22 ou supérieur est requis dans Program Files. Version détectée : $versionOutput" }
        return [pscustomobject]@{ NodePath = $nodePath; NpmPath = $npmPath; Version = $versionOutput }
    }
    throw "Aucun Node.js 22 ou supérieur dans un emplacement protégé sous Program Files n'a été détecté. Installez Node.js pour tous les utilisateurs, puis relancez Setup.cmd."
}

function Test-MicrosoftPowerShellSigner {
    [CmdletBinding()]
    param([AllowNull()][string]$Subject)

    if ([string]::IsNullOrWhiteSpace($Subject)) { return $false }
    return [regex]::IsMatch($Subject, '(?:^|,\s*)O=Microsoft Corporation(?:,|$)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Assert-MicrosoftPowerShellExecutable {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not [IO.Path]::IsPathRooted($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Le binaire PowerShell doit exister à un chemin absolu : $Path"
    }

    $trustedPath = Assert-PowerShellMcpTrustedExecutable -Path $Path -AllowedRoots ((Get-PowerShellMcpProgramFilesRootCollection) + @((Get-PowerShellMcpWindowsRoot)))
    $signature = Get-AuthenticodeSignature -FilePath $trustedPath
    if ($signature.Status -ne "Valid" -or $null -eq $signature.SignerCertificate -or -not (Test-MicrosoftPowerShellSigner -Subject $signature.SignerCertificate.Subject)) {
        throw "Le binaire PowerShell $Path ne possède pas une signature Microsoft valide."
    }

    return [IO.Path]::GetFullPath($Path)
}

function Get-PowerShellMcpVersionStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$VersionOutput)

    $normalizedOutput = $VersionOutput.Trim()
    if ($normalizedOutput -notmatch "^PowerShell (?<major>\d+)\.(?<minor>\d+)\.(?<patch>\d+)(?<prerelease>-[0-9A-Za-z.-]+)?$") {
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

    $orderedCandidates = @($Candidates | Sort-Object -Property @{ Expression = { $_.VersionStatus.CoreVersion }; Descending = $true }, @{ Expression = { $_.VersionStatus.IsPrerelease }; Descending = $false }, @{ Expression = { [regex]::Replace($_.VersionStatus.Version, "\d+", { param($match) $match.Value.PadLeft(10, [char]"0") }) }; Descending = $true })
    return $orderedCandidates[0]
}

function Get-PowerShellMcpCandidatePath {
    [CmdletBinding()]
    param(
        [object[]]$PathCommands,
        [string[]]$InstallationRoots,
        [string[]]$AppPathKeys
    )

    $candidatePaths = @()
    if (-not $PSBoundParameters.ContainsKey("PathCommands")) {
        try {
            $PathCommands = @(Get-Command "pwsh.exe" -CommandType Application -All -ErrorAction Stop)
        }
        catch {
            Write-Information -MessageData "Détection de pwsh.exe dans PATH impossible : $($_.Exception.Message)" -InformationAction Continue
            $PathCommands = @()
        }
    }
    foreach ($pathCommand in $PathCommands) {
        try {
            $candidatePaths += [IO.Path]::GetFullPath([string]$pathCommand.Source)
        }
        catch {
            Write-Information -MessageData "Candidat PowerShell provenant de PATH rejeté : chemin invalide. Détail : $($_.Exception.Message)" -InformationAction Continue
        }
    }

    if (-not $PSBoundParameters.ContainsKey("InstallationRoots")) {
        $InstallationRoots = @()
        foreach ($programFilesRoot in (Get-PowerShellMcpProgramFilesRootCollection)) {
            $InstallationRoots += (Join-Path $programFilesRoot "PowerShell")
        }
        if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
            $InstallationRoots += (Join-Path $env:LOCALAPPDATA "Programs\PowerShell")
        }
    }

    foreach ($root in $InstallationRoots) {
        try {
            if (-not (Test-Path -LiteralPath $root -PathType Container -ErrorAction Stop)) { continue }
            $candidatePaths += (Join-Path $root "pwsh.exe")
            try {
                $versionDirectories = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction Stop)
            }
            catch {
                Write-Information -MessageData "Énumération du dossier PowerShell '$root' impossible ; les autres emplacements seront examinés. Détail : $($_.Exception.Message)" -InformationAction Continue
                continue
            }
            foreach ($directory in $versionDirectories) {
                try { $candidatePaths += (Join-Path $directory.FullName "pwsh.exe") }
                catch { Write-Information -MessageData "Dossier de version PowerShell '$($directory.FullName)' ignoré : $($_.Exception.Message)" -InformationAction Continue }
            }
        }
        catch {
            Write-Information -MessageData "Emplacement PowerShell '$root' ignoré après une erreur de lecture : $($_.Exception.Message)" -InformationAction Continue
        }
    }

    if (-not $PSBoundParameters.ContainsKey("AppPathKeys")) {
        $AppPathKeys = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\pwsh.exe",
            "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\pwsh.exe",
            "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\pwsh.exe"
        )
    }
    foreach ($key in $AppPathKeys) {
        try {
            if (-not (Test-Path -LiteralPath $key -ErrorAction Stop)) { continue }
            $registeredPath = (Get-Item -LiteralPath $key -ErrorAction Stop).GetValue("")
            if (-not [string]::IsNullOrWhiteSpace($registeredPath)) {
                $candidatePaths += [IO.Path]::GetFullPath([string]$registeredPath)
            }
        }
        catch {
            Write-Information -MessageData "Entrée de registre PowerShell '$key' ignorée après une erreur de lecture : $($_.Exception.Message)" -InformationAction Continue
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
    if ($null -eq $Configuration) { throw "La configuration du tunnel est absente." }

    $validCandidates = @()
    if ($PSBoundParameters.ContainsKey("CandidatePaths")) { $detectedCandidatePaths = $CandidatePaths }
    else { $detectedCandidatePaths = Get-PowerShellMcpCandidatePath }
    $trustedRoots = (Get-PowerShellMcpProgramFilesRootCollection) + @((Get-PowerShellMcpWindowsRoot))

    foreach ($candidatePath in $detectedCandidatePaths) {
        if ([string]::IsNullOrWhiteSpace($candidatePath)) {
            Write-Information -MessageData "Un candidat PowerShell vide a été ignoré." -InformationAction Continue
            continue
        }
        try {
            $fullCandidatePath = [IO.Path]::GetFullPath($candidatePath)
            if (-not (Test-Path -LiteralPath $fullCandidatePath -PathType Leaf -ErrorAction Stop)) {
                Write-Information -MessageData "PowerShell détecté à '$fullCandidatePath' ignoré : le fichier est absent." -InformationAction Continue
                continue
            }
            if (-not (Test-PowerShellMcpPathWithinRoot -Path $fullCandidatePath -AllowedRoots $trustedRoots)) {
                Write-Information -MessageData "PowerShell détecté à $fullCandidatePath ignoré : l'installation n'est pas située dans Program Files ou Windows." -InformationAction Continue
                continue
            }
            $trustedCandidatePath = Assert-PowerShellMcpTrustedExecutable -Path $fullCandidatePath -AllowedRoots $trustedRoots
            $signature = Get-AuthenticodeSignature -FilePath $trustedCandidatePath -ErrorAction Stop
            if ($signature.Status -ne "Valid" -or $null -eq $signature.SignerCertificate -or -not (Test-MicrosoftPowerShellSigner -Subject $signature.SignerCertificate.Subject)) {
                Write-Information -MessageData "PowerShell détecté à $fullCandidatePath ignoré : signature Microsoft absente ou invalide." -InformationAction Continue
                continue
            }
            $executable = Assert-MicrosoftPowerShellExecutable -Path $trustedCandidatePath
            $versionOutput = (& $executable --version).Trim()
            if ($LASTEXITCODE -ne 0) {
                Write-Information -MessageData "PowerShell détecté à $fullCandidatePath ignoré : impossible de lire sa version (code $LASTEXITCODE)." -InformationAction Continue
                continue
            }
            $versionStatus = Get-PowerShellMcpVersionStatus -VersionOutput $versionOutput
            if ($null -eq $versionStatus) {
                Write-Information -MessageData "PowerShell détecté à $fullCandidatePath ignoré : version antérieure à 7.0.0 ou format non reconnu." -InformationAction Continue
                continue
            }
            $validCandidates += [pscustomobject]@{ Source = $executable; VersionStatus = $versionStatus }
        }
        catch {
            Write-Information -MessageData "Candidat PowerShell '$candidatePath' rejeté après une erreur de validation ; les autres candidats restent examinés. Détail : $($_.Exception.Message)" -InformationAction Continue
        }
    }

    if ($validCandidates.Count -gt 0) {
        $selectedCandidate = Select-PowerShellMcpVersion -Candidates $validCandidates
        if ($selectedCandidate.VersionStatus.IsPrerelease) {
            Write-Information -MessageData "Préversion PowerShell $($selectedCandidate.VersionStatus.Version) sélectionnée. Elle peut contenir des régressions." -InformationAction Continue
        }
        else { Write-Information -MessageData "PowerShell $($selectedCandidate.VersionStatus.Version) sélectionné." -InformationAction Continue }
        return [IO.Path]::GetFullPath($selectedCandidate.Source)
    }

    if ([string]::IsNullOrWhiteSpace((Get-PowerShellMcpWindowsRoot))) {
        throw "Aucune installation PowerShell 7 compatible n'a été détectée et SystemRoot est absent."
    }
    $windowsPowerShellExecutable = Join-Path (Get-PowerShellMcpWindowsRoot) "System32\WindowsPowerShell\v1.0\powershell.exe"
    $legacyExecutable = Assert-MicrosoftPowerShellExecutable -Path $windowsPowerShellExecutable
    $legacyVersion = (& $legacyExecutable -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
    if ($LASTEXITCODE -ne 0 -or $legacyVersion -notmatch "^5\.1\.") {
        throw "Aucun PowerShell 7 compatible n'a été détecté et Windows PowerShell 5.1 n'a pas pu être validé."
    }
    Write-Information -MessageData "Aucun PowerShell 7 compatible et protégé n'a été retenu. Windows PowerShell 5.1 sera utilisé." -InformationAction Continue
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

Export-ModuleMember -Function Test-MicrosoftPowerShellSigner, Get-PowerShellMcpProgramFilesRoot, Get-PowerShellMcpProgramFilesRootCollection, Get-PowerShellMcpWindowsRoot, Enter-PowerShellMcpRuntimeLock, Exit-PowerShellMcpRuntimeLock, Stop-PowerShellMcpProcessTree, Read-MaskedInput, Protect-LocalSecret, Unprotect-LocalSecret, Read-TunnelConfiguration, Test-PowerShellMcpPathWithinRoot, Assert-PowerShellMcpTrustedPath, Assert-PowerShellMcpTrustedExecutable, Assert-PowerShellMcpTrustedTree, Protect-PowerShellMcpRuntime, Install-PowerShellMcpRuntime, Resolve-PowerShellMcpNodeRuntime, Initialize-PowerShellMcpNodeEnvironment, Initialize-PowerShellMcpTunnelEnvironment, Assert-MicrosoftPowerShellExecutable, Get-PowerShellMcpVersionStatus, Select-PowerShellMcpVersion, Get-PowerShellMcpCandidatePath, Resolve-PowerShellMcpExecutable, Get-McpCommandLine, ConvertTo-WindowsCommandLineArgument, Invoke-TunnelClient, Get-FileSha256, Assert-FileSha256
