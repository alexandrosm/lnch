# Running external programs: argument quoting, UTF-8 output, and process trees.

function script:ConvertTo-LnchQuotedArgument {
    # One argument for a Windows command line, the way C programs split it. cmd.exe
    # ignores backslash escapes when it tracks quotes, so batch files get "" instead.
    param([AllowEmptyString()][string]$Value, [switch]$Batch)
    $quote = if ($Batch) { '""' } else { '\"' }
    '"' + (($Value -replace '(\\*)"', ('$1$1' + $quote)) -replace '(\\+)\z', '$1$1') + '"'
}

function script:ConvertTo-LnchLegacyArgument {
    # For the calls where PowerShell leaves the quotes inside an argument alone. It adds
    # the outer ones when it sees a space outside quotes, and versions disagree on which
    # quotes count, so there has to be a space before the first one. In a prompt an
    # extra leading space changes nothing.
    param([string]$Value, [switch]$Batch)
    if ($Value -notmatch '\s') { return ConvertTo-LnchQuotedArgument $Value -Batch:$Batch }
    if ($Value -notmatch '\A[^"]*\s') { $Value = " $Value" }
    $quote = if ($Batch) { '""' } else { '\"' }
    $Value = $Value -replace '(\\*)"', ('$1$1' + $quote)
    # Windows PowerShell also forgets that a trailing backslash escapes its closing quote.
    if ($PSVersionTable.PSVersion.Major -lt 6) { $Value = $Value -replace '(\\+)\z', '$1$1' }
    $Value
}

function script:ConvertTo-LnchCommandLine {
    param([string[]]$Arguments = @())
    (@($Arguments) | ForEach-Object {
        if ($_ -eq '' -or $_ -match '[\s"]') { ConvertTo-LnchQuotedArgument $_ } else { $_ }
    }) -join ' '
}

function script:ConvertTo-LnchAgentArguments {
    # Before 7.3, PowerShell passes an argument's own double quotes and trailing
    # backslash on unescaped, so one prompt arrives as several arguments. Every version
    # still does that for batch files, where cmd then runs whatever follows an "&".
    param([Parameter(Mandatory)][string]$Command, [string[]]$Arguments = @())
    $target = Get-Command $Command -ErrorAction SilentlyContinue | Select-Object -First 1
    while ($target -and $target.CommandType -eq 'Alias') { $target = $target.ResolvedCommand }
    $batch = $target -and $target.CommandType -eq 'Application' -and $target.Source -match '\.(cmd|bat)$'
    # npm installs agents as .ps1 shims, which hand their arguments to a program.
    $external = $target -and $target.CommandType -in @('Application', 'ExternalScript')
    $passing = Get-Variable -Name PSNativeCommandArgumentPassing -ValueOnly -ErrorAction SilentlyContinue
    $unescaped = $batch -or ($external -and (-not $passing -or [string]$passing -eq 'Legacy'))
    foreach ($argument in $Arguments) {
        if ($unescaped -and $argument -match '["&|<>^\\]') { ConvertTo-LnchLegacyArgument $argument -Batch:$batch } else { $argument }
    }
}

function script:Stop-LnchProcessTree {
    # Process.Kill reaches descendants only on .NET Core.
    param([Parameter(Mandatory)][int]$Id)
    $ErrorActionPreference = 'Continue'
    & (Join-Path ([Environment]::SystemDirectory) 'taskkill.exe') /PID $Id /T /F *> $null
}

function script:Get-LnchCommandOutput {
    # A program's output as UTF-8 text, or $null when it fails. PowerShell would decode
    # it with the console's legacy code page and garble every non-ASCII name and path.
    param([Parameter(Mandatory)][string]$Path, [string[]]$Arguments = @(), [int]$TimeoutMs = -1)
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Path
    $info.Arguments = ConvertTo-LnchCommandLine $Arguments
    $info.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $process = [System.Diagnostics.Process]::Start($info)
    try {
        $process.StandardInput.Close()
        $output = $process.StandardOutput.ReadToEndAsync()
        $null = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutMs) -or $process.ExitCode -ne 0) { return $null }
        $output.Result
    } finally {
        if (-not $process.HasExited) { Stop-LnchProcessTree $process.Id }
        $process.Dispose()
    }
}
