function Invoke-PowerShellMcpHostSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [string[]]$ScriptArguments = @()
    )

    $selectedExecutable = Resolve-PowerShellMcpExecutable -Configuration ([pscustomobject]@{}) 6>$null
    $currentExecutable = [IO.Path]::GetFullPath((Get-Process -Id $PID).Path)
    $selectedExecutable = [IO.Path]::GetFullPath($selectedExecutable)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    $isAdministrator = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($currentExecutable -ieq $selectedExecutable -and $isAdministrator) {
        return $null
    }

    $arguments = @("-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $ScriptPath) + $ScriptArguments
    $argumentLine = (@($arguments | ForEach-Object { ConvertTo-WindowsCommandLineArgument -Argument $_ }) -join " ")
    $startParameters = @{
        FilePath = $selectedExecutable
        ArgumentList = $argumentLine
        WorkingDirectory = (Split-Path -Parent (Split-Path -Parent $ScriptPath))
        Wait = $true
        PassThru = $true
    }
    if (-not $isAdministrator) {
        $startParameters.Verb = "RunAs"
    }

    $child = Start-Process @startParameters
    return [int]$child.ExitCode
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
        $event = ConvertFrom-Json -InputObject $Line -ErrorAction Stop
        foreach ($field in @("timestamp", "time", "ts")) {
            $property = $event.PSObject.Properties[$field]
            if ($null -ne $property -and $property.Value) {
                $timestamp = ([DateTimeOffset]::Parse([string]$property.Value)).ToLocalTime().ToString("HH:mm:ss")
                break
            }
        }
        if ($event.level) { $level = ([string]$event.level).ToUpperInvariant() }
        if ($event.component) { $component = [string]$event.component }
        elseif ($event.logger) { $component = [string]$event.logger }
        if ($event.msg) { $message = [string]$event.msg }
        elseif ($event.message) { $message = [string]$event.message }
        elseif ($event.event) { $message = [string]$event.event }
        foreach ($field in @("status", "duration", "operation", "request_id", "channel", "method", "exitCode")) {
            $property = $event.PSObject.Properties[$field]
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

    $queue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    $outputHandler = [Diagnostics.DataReceivedEventHandler]{
        param($sender, $eventArgs)
        if ($null -ne $eventArgs.Data) { $queue.Enqueue([pscustomobject]@{ Component = $Component; Line = $eventArgs.Data }) }
    }
    $errorHandler = [Diagnostics.DataReceivedEventHandler]{
        param($sender, $eventArgs)
        if ($null -ne $eventArgs.Data) { $queue.Enqueue([pscustomobject]@{ Component = $Component; Line = $eventArgs.Data }) }
    }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $started = $false
    $process.add_OutputDataReceived($outputHandler)
    $process.add_ErrorDataReceived($errorHandler)
    try {
        if (-not $process.Start()) { throw "Le processus tunnel-client n’a pas pu démarrer." }
        $started = $true
        $process.BeginOutputReadLine()
        $process.BeginErrorReadLine()
        while (-not $process.WaitForExit(100)) {
            $entry = $null
            while ($queue.TryDequeue([ref]$entry)) {
                Write-PowerShellMcpLogLine -Line $entry.Line -DefaultComponent $entry.Component
                $entry = $null
            }
        }
        $process.WaitForExit()
        $entry = $null
        while ($queue.TryDequeue([ref]$entry)) {
            Write-PowerShellMcpLogLine -Line $entry.Line -DefaultComponent $entry.Component
            $entry = $null
        }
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
            $process.remove_OutputDataReceived($outputHandler)
            $process.remove_ErrorDataReceived($errorHandler)
            $process.Dispose()
        }
    }
}

Export-ModuleMember -Function Invoke-PowerShellMcpHostSelection, Write-PowerShellMcpLogLine, Invoke-TunnelClientWithPresentation
