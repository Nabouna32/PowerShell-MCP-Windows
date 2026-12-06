function Get-PowerShellMcpStartProcessFailureExitCode {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Exception]$Exception)
    $currentException = $Exception
    while ($null -ne $currentException) {
        if ($currentException -is [System.ComponentModel.Win32Exception] -and $currentException.NativeErrorCode -eq 1223) { return 1223 }
        if (($currentException.HResult -band 65535) -eq 1223) { return 1223 }
        $currentException = $currentException.InnerException
    }
    return 1
}

[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingWriteHost", "", Justification = "La saisie masquée doit écrire caractère par caractère sans exposer le texte dans le pipeline.")]
function Read-MaskedInput {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [switch]$AsSecureString,
        [scriptblock]$ReadKey,
        [scriptblock]$WriteText
    )

    if ($null -ne $WriteText) { & $WriteText $Prompt }
    else { [Console]::Write($Prompt) }
    $builder = [Text.StringBuilder]::new()

    while ($true) {
        if ($null -ne $ReadKey) { $keyInfo = & $ReadKey }
        else { $keyInfo = [Console]::ReadKey($true) }

        if ($keyInfo.Key -eq [ConsoleKey]::Enter) { break }
        if ($keyInfo.Key -eq [ConsoleKey]::Backspace) {
            if ($builder.Length -gt 0) {
                [void]$builder.Remove($builder.Length - 1, 1)
                if ($null -ne $WriteText) { & $WriteText "`b `b" }
                else { [Console]::Write("`b `b") }
            }
            continue
        }

        $character = [char]$keyInfo.Character
        if ([char]::IsControl($character)) { continue }
        [void]$builder.Append($character)
        if ($null -ne $WriteText) { & $WriteText "*" }
        else { [Console]::Write("*") }
    }

    if ($null -ne $WriteText) { & $WriteText ([Environment]::NewLine) }
    else { [Console]::WriteLine() }

    if ($AsSecureString) {
        $secureValue = [Security.SecureString]::new()
        foreach ($character in $builder.ToString().ToCharArray()) { $secureValue.AppendChar($character) }
        $secureValue.MakeReadOnly()
        return $secureValue
    }
    return $builder.ToString()
}

function Invoke-PowerShellMcpHostSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [string[]]$ScriptArguments = @()
    )
    $selectedExecutable = Resolve-PowerShellMcpExecutable 6>$null
    $currentExecutable = [IO.Path]::GetFullPath((Get-Process -Id $PID).Path)
    $selectedExecutable = [IO.Path]::GetFullPath($selectedExecutable)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    $isAdministrator = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($currentExecutable -ieq $selectedExecutable -and $isAdministrator) { return $null }

    $arguments = @("-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $ScriptPath) + $ScriptArguments
    $argumentLine = (@($arguments | ForEach-Object { ConvertTo-WindowsCommandLineArgument -Argument $_ }) -join " ")
    $startParameters = @{
        FilePath = $selectedExecutable
        ArgumentList = $argumentLine
        WorkingDirectory = (Split-Path -Parent (Split-Path -Parent $ScriptPath))
        Wait = $true
        PassThru = $true
        ErrorAction = "Stop"
    }
    if (-not $isAdministrator) { $startParameters.Verb = "RunAs" }
    try {
        $child = Start-Process @startParameters
        return [int]$child.ExitCode
    }
    catch {
        $exitCode = Get-PowerShellMcpStartProcessFailureExitCode -Exception $_.Exception
        if ($exitCode -eq 1223) {
            Write-Information -MessageData "Élévation administrateur refusée ou annulée. Aucune installation ni aucun démarrage n'a été effectué." -InformationAction Continue
        }
        else {
            Write-Information -MessageData "Impossible de démarrer PowerShell '$selectedExecutable'. Détail : $($_.Exception.Message)" -InformationAction Continue
        }
        return $exitCode
    }
}
function Write-PowerShellMcpColoredText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ConsoleColor]$ForegroundColor,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [switch]$NoNewline
    )

    $Host.UI.Write($ForegroundColor, $Host.UI.RawUI.BackgroundColor, $Text)
    if (-not $NoNewline) {
        $Host.UI.WriteLine()
    }
}

function Write-PowerShellMcpLogLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Line,
        [Parameter(Mandatory)][string]$DefaultComponent
    )

    $timestamp = Get-Date -Format "HH:mm:ss"
    $level = "INFO"
    $component = $DefaultComponent
    $message = $Line
    $details = ""
    if ($Line.StartsWith("{")) {
        $logEvent = ConvertFrom-Json -InputObject $Line -ErrorAction Stop
        foreach ($field in @("timestamp", "time", "ts")) {
            $property = $logEvent.PSObject.Properties[$field]
            if ($null -ne $property -and $property.Value) {
                $timestamp = ([DateTimeOffset]::Parse([string]$property.Value)).ToLocalTime().ToString("HH:mm:ss")
                break
            }
        }
        if ($logEvent.level) { $level = ([string]$logEvent.level).ToUpperInvariant() }
        if ($logEvent.component) { $component = [string]$logEvent.component }
        elseif ($logEvent.logger) { $component = [string]$logEvent.logger }
        if ($logEvent.msg) { $message = [string]$logEvent.msg }
        elseif ($logEvent.message) { $message = [string]$logEvent.message }
        elseif ($logEvent.event) { $message = [string]$logEvent.event }
        foreach ($field in @("status", "duration", "operation", "request_id", "channel", "method", "exitCode")) {
            $property = $logEvent.PSObject.Properties[$field]
            if ($null -ne $property -and $property.Value) {
                $details += " $field=$($property.Value)"
            }
        }
    }
    else {
        if ($Line -match "\b(ERROR|FATAL)\b") { $level = "ERROR" }
        elseif ($Line -match "\b(WARN|WARNING)\b") { $level = "WARN" }
        elseif ($Line -match "\b(DEBUG|TRACE)\b") { $level = "DEBUG" }
        $timeMatch = [regex]::Match($Line, '^\[?(?<time>\d{2}:\d{2}:\d{2})[^]]*\]?\s*')
        if ($timeMatch.Success) { $timestamp = $timeMatch.Groups["time"].Value }
        $message = $Line -replace '^\[?\d{2}:\d{2}:\d{2}[^]]*\]?\s*', ''
    }

    $message = $message -replace '(?i)((?:api[_-]?key|token|secret|password|authorization)\s*[:=]\s*)["'']?[^\s,"'']+', '$1[masqué]'
    $details = $details -replace '(?i)((?:api[_-]?key|token|secret|password|authorization)\s*[:=]\s*)["'']?[^\s,"'']+', '$1[masqué]'
    $levelColor = switch ($level) {
        { $_ -in @("ERROR", "FATAL") } { "Red"; break }
        { $_ -in @("WARN", "WARNING") } { "Yellow"; break }
        { $_ -in @("DEBUG", "TRACE") } { "DarkGray"; break }
        default { "Green" }
    }
    Write-PowerShellMcpColoredText -ForegroundColor Cyan -Text $timestamp -NoNewline
    Write-PowerShellMcpColoredText -ForegroundColor Gray -Text "  " -NoNewline
    Write-PowerShellMcpColoredText -ForegroundColor $levelColor -Text ($level.PadRight(5)) -NoNewline
    Write-PowerShellMcpColoredText -ForegroundColor Gray -Text "  " -NoNewline
    Write-PowerShellMcpColoredText -ForegroundColor Magenta -Text "[$component]" -NoNewline
    Write-PowerShellMcpColoredText -ForegroundColor Gray -Text " $message" -NoNewline
    if ($details) { Write-PowerShellMcpColoredText -ForegroundColor DarkGray -Text "  $($details.Trim())" -NoNewline }
    Write-PowerShellMcpColoredText -ForegroundColor Gray -Text ""
    return [pscustomobject]@{ Timestamp = $timestamp; Level = $level; Component = $component; Message = $message; Details = $details }
}

function Invoke-TunnelClientWithPresentation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CommandPath,
        [Parameter(Mandatory)][string[]]$Arguments,
        [string]$Component = "TUNNEL"
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $CommandPath
    $startInfo.Arguments = (@($Arguments | ForEach-Object { ConvertTo-WindowsCommandLineArgument -Argument $_ }) -join " ")
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $started = $false
    try {
        if (-not $process.Start()) { throw "Le processus tunnel-client n’a pas pu démarrer." }
        $started = $true
        $outputTask = $process.StandardOutput.ReadLineAsync()
        $errorTask = $process.StandardError.ReadLineAsync()
        $outputEnded = $false
        $errorEnded = $false

        while (-not $outputEnded -or -not $errorEnded -or -not $process.HasExited) {
            if (-not $outputEnded -and $outputTask.IsCompleted) {
                $line = $outputTask.GetAwaiter().GetResult()
                if ($null -eq $line) {
                    $outputEnded = $true
                }
                else {
                    Write-PowerShellMcpLogLine -Line $line -DefaultComponent $Component | Out-Null
                    $outputTask = $process.StandardOutput.ReadLineAsync()
                }
            }
            if (-not $errorEnded -and $errorTask.IsCompleted) {
                $line = $errorTask.GetAwaiter().GetResult()
                if ($null -eq $line) {
                    $errorEnded = $true
                }
                else {
                    Write-PowerShellMcpLogLine -Line $line -DefaultComponent $Component | Out-Null
                    $errorTask = $process.StandardError.ReadLineAsync()
                }
            }
            [void]$process.WaitForExit(50)
        }

        $process.WaitForExit()
        return [int]$process.ExitCode
    }
    finally {
        try {
            if ($started -and -not $process.HasExited) {
                Stop-PowerShellMcpProcessTree -ProcessId $process.Id -Confirm:$false -WhatIf:$false
                if (-not $process.WaitForExit(5000)) {
                    throw "Le processus tunnel-client n’a pas terminé après la demande d’arrêt."
                }
            }
        }
        finally {
            $process.Dispose()
        }
    }
}

Export-ModuleMember -Function Read-MaskedInput, Get-PowerShellMcpStartProcessFailureExitCode, Invoke-PowerShellMcpHostSelection
