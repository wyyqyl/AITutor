[CmdletBinding()]
param([switch]$PrepareOnly)

$ErrorActionPreference = 'Stop'
$arguments = @(Join-Path $PSScriptRoot 'deploy_vps.py')
if ($PrepareOnly) { $arguments += '--prepare-only' }

if (Get-Command py -CommandType Application -ErrorAction SilentlyContinue) {
    py -3 @arguments
} elseif ($env:OS -eq 'Windows_NT') {
    python @arguments
} else {
    python3 @arguments
}
exit $LASTEXITCODE
