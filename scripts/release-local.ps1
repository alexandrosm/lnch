# Reproducible local release packaging for lnch.
# Usage: ./scripts/release-local.ps1 -Tag v0.5.2
# Order matters: the TAG must exist before git archive can read it.
# Uses raw .NET SHA256 - no cmdlet availability required.
param([Parameter(Mandatory)][string]$Tag)
$ErrorActionPreference = 'Stop'
$repoRoot = (git rev-parse --show-toplevel).Trim()
if (-not $repoRoot) { throw 'not inside a git repository' }
Set-Location $repoRoot

# fail fast if the tag is missing locally
git rev-parse -q --verify "refs/tags/$Tag" | Out-Null
if ($LASTEXITCODE -ne 0) {
    git tag -a $Tag -m "$Tag"
    if ($LASTEXITCODE -ne 0) { throw "failed to create tag $Tag" }
    Write-Output ("created tag {0}" -f $Tag)
}

# The PowerShell installer uses the zip. The Bash one uses the tar.gz, because many
# machines have no unzip.
$sums = ''
foreach ($format in 'zip', 'tar.gz') {
    $asset = "lnch-$Tag.$format"
    $path = Join-Path $repoRoot $asset
    git archive "--format=$format" "--output=$path" $Tag
    if ($LASTEXITCODE -ne 0) { throw "failed to package $asset" }
    $size = (Get-Item -LiteralPath $path).Length
    if ($size -lt 1000) { throw "$asset is suspiciously small - refusing" }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($path)
        try {
            $bytes = $sha.ComputeHash($stream)
        } finally {
            $stream.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
    $hash = ($bytes | ForEach-Object { $_.ToString('x2') }) -join ''
    $sums += "$hash  $asset`n"
    Write-Output "packaged $asset ($size bytes, sha256 $hash)"
}
[System.IO.File]::WriteAllText((Join-Path $repoRoot 'SHA256SUMS'), $sums, (New-Object System.Text.UTF8Encoding($false)))

Write-Output 'publish:'
Write-Output ("  gh release create {0} lnch-{0}.zip lnch-{0}.tar.gz SHA256SUMS --title {0} --generate-notes" -f $Tag)
Write-Output 'replace existing assets:'
Write-Output ("  gh release upload {0} lnch-{0}.zip lnch-{0}.tar.gz SHA256SUMS --clobber" -f $Tag)
