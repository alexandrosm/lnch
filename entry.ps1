# CLI shim entry: maps flat argv onto the `lnch` function.
# Called by shell/lnch-cli.cmd (cmd doskey macro) and shell/lnch.sh (bash/zsh).
# Flags: see lnch --help, and the option tables in Lnch.ps1 for the full list.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Lnch.ps1')

$call = ConvertFrom-LnchCliArguments -Arguments $args
$exitCode = 0
lnch @call -ExitCode ([ref]$exitCode)
exit $exitCode
