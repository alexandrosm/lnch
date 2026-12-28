# Removes lnch and legacy project-starter profile lines.
# Already-open shells keep loaded functions until restarted.
& (Join-Path $PSScriptRoot 'install.ps1') -Remove
Write-Host ''
Write-Host 'Project .lnch.json metadata files remain intentionally.'
