# Installs/updates the `lnch` line in PowerShell profiles, or removes it (-Remove).
# Removes both lnch and legacy project-starter profile lines (clean cutover).
param(
    [switch]$Remove,
    [string]$Documents = [Environment]::GetFolderPath('MyDocuments')
)
$ErrorActionPreference = 'Stop'

function ConvertTo-ProfileLiteral([string]$Path) {
    # ASCII only: without a byte order mark, PowerShell 5.1 and 7 read a profile in
    # different encodings, and either would garble a path with other characters.
    if ($Path -notmatch '[^\x20-\x7E]') { return "'" + $Path.Replace("'", "''") + "'" }
    $text = foreach ($character in $Path.ToCharArray()) {
        if ($character -match '[^\x20-\x7E]') { '$([char]0x{0:X4})' -f [int]$character }
        elseif ('"$`'.Contains([string]$character)) { '`' + $character }
        else { $character }
    }
    '"' + ($text -join '') + '"'
}

function Edit-Profile([string]$Path, [string]$Line) {
    # Swaps our line and leaves every other byte alone, whatever the encoding: Latin-1
    # maps each byte to one character and back. Returns the number of lines removed.
    $bytes = if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllBytes($Path) } else { New-Object byte[] 0 }
    $mark = if ($bytes.Length -ge 2) { '{0:X2}{1:X2}' -f $bytes[0], $bytes[1] } else { '' }
    $encoding = switch ($mark) {
        'FFFE' { [Text.Encoding]::Unicode }
        'FEFF' { [Text.Encoding]::BigEndianUnicode }
        default { [Text.Encoding]::GetEncoding(28591) }
    }
    $before = $encoding.GetString($bytes)
    # A byte order mark can sit in front of our line and has to survive it.
    $ours = New-Object regex '(?m)^(\uFEFF|\u00EF\u00BB\u00BF)?[^\r\n]*#[ \t]*(?:lnch|project-starter)[ \t]*\r?(?:\n|\z)'
    $after = $ours.Replace($before, '$1')
    if ($Line) {
        if ($after -and -not $after.EndsWith("`n")) { $after += "`r`n" }
        $after += "$Line`r`n"
    }
    if ($after -cne $before) { [IO.File]::WriteAllBytes($Path, $encoding.GetBytes($after)) }
    $ours.Matches($before).Count
}

$profiles = @(
    (Join-Path $Documents 'PowerShell\profile.ps1'),
    (Join-Path $Documents 'WindowsPowerShell\profile.ps1')
)

if ($Remove) {
    foreach ($p in $profiles) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $removed = Edit-Profile $p
        if ($removed) { Write-Host "removed $removed line(s) from $p" }
        else { Write-Host "nothing to remove: $p" }
    }
    return
}

$src = Join-Path $PSScriptRoot 'Lnch.ps1'
if (-not (Test-Path -LiteralPath $src)) { throw "Lnch.ps1 not found next to install.ps1 ($PSScriptRoot)" }
$literal = ConvertTo-ProfileLiteral $src
$line = "if (Test-Path -LiteralPath $literal) { . $literal }  # lnch"

foreach ($p in $profiles) {
    $dir = Split-Path $p -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $null = Edit-Profile $p $line
    Write-Host "installed/updated: $p"
}

$effective = $null
try { $effective = Get-ExecutionPolicy } catch { }
if ($effective -eq 'Restricted') {
    try { Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force }
    catch { Write-Warning "could not relax execution policy: $_" }
}

Write-Host ''
Write-Host 'ready. open a NEW PowerShell window, then:'
Write-Host '  lnch                    # dashboard; Enter opens a project tab'
Write-Host '  lnch my-project         # create/resume one project'
Write-Host '  lnch my-task fix bug    # initial prompt'
Write-Host '  lnch --help             # everything else'
