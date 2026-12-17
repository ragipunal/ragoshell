# ci/clean-wincred-test-keys.ps1 -- Remove orphaned test entries from Windows Credential Manager.
#
#   .\ci\clean-wincred-test-keys.ps1          # Dry run (default): lists matching test entries
#   .\ci\clean-wincred-test-keys.ps1 -Apply   # Deletes matching orphaned test entries
#
# Only deletes hashed per-directory test keys and leaked unit-test-* round-trip entries.
# Primary credentials (<Product>/<id>-key, <Product>/ai/*, <Product>/cloud/*) are never touched,
# and any active custom <PRODUCT>_CONFIG_DIR in the current environment is preserved.

param(
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

$brandText = Get-Content (Join-Path $root 'cmake\RagoShellDefaults.cmake') -Raw
function Get-Brand([string]$key) {
    if ($brandText -match "set\($key\s+`"([^`"]+)`"\)") { return $Matches[1] }
    throw "$key not found in cmake/RagoShellDefaults.cmake"
}

$productName = Get-Brand 'RAGO_PRODUCT_NAME'
$productId   = (Get-Brand 'RAGO_PRODUCT_ID').ToLowerInvariant()
$envPrefix   = $productId.ToUpperInvariant()

function Get-QtCleanPath([string]$rawPath) {
    if ([string]::IsNullOrWhiteSpace($rawPath)) { return '' }
    $p = $rawPath.Trim().Replace('\', '/')
    while ($p.Length -gt 1 -and $p.EndsWith('/')) {
        if ($p.Length -eq 3 -and $p[1] -eq ':') { break }
        $p = $p.Substring(0, $p.Length - 1)
    }
    return $p
}

function Get-HexDigest([string]$text, [string]$algo, [int]$hexChars) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    $hasher = [System.Security.Cryptography.HashAlgorithm]::Create($algo)
    try {
        $hash = $hasher.ComputeHash($bytes)
    } finally {
        $hasher.Dispose()
    }
    return ([System.BitConverter]::ToString($hash).Replace('-', '').ToLowerInvariant()).Substring(0, $hexChars)
}

$protectedSha1  = ''
$protectedSha256 = ''
$activeConfigDir = [Environment]::GetEnvironmentVariable("${envPrefix}_CONFIG_DIR")
if (-not [string]::IsNullOrWhiteSpace($activeConfigDir)) {
    $cleanCfg = Get-QtCleanPath $activeConfigDir
    if ($cleanCfg) {
        $protectedSha1   = Get-HexDigest $cleanCfg 'SHA1' 12
        $protectedSha256 = Get-HexDigest $cleanCfg 'SHA256' 16
    }
}

$escapedName = [regex]::Escape($productName)
$escapedId   = [regex]::Escape($productId)
$targetLinePattern = "^\s*[^:]+:\s*(${escapedName}/\S+)\s*$"
$ephemeralPatterns = @(
    "^${escapedName}/${escapedId}-key-([0-9a-f]{12})$",
    "^${escapedName}/(?:ai|cloud):([0-9a-f]{16})/.+$",
    "^${escapedName}/unit-test-[0-9a-fA-F]{36}$"
)

$rawList = @(& cmdkey "/list:${productName}*" 2>&1 | ForEach-Object { "$_" })
$targets = New-Object 'System.Collections.Generic.List[string]'
$seen = New-Object 'System.Collections.Generic.HashSet[string]'

foreach ($line in $rawList) {
    if ($line -match $targetLinePattern) {
        $target = $Matches[1]
        if (-not $seen.Add($target)) { continue }

        $matched = $false
        if ($target -match $ephemeralPatterns[0]) {
            if ($protectedSha1 -and $Matches[1] -eq $protectedSha1) { continue }
            $matched = $true
        } elseif ($target -match $ephemeralPatterns[1]) {
            if ($protectedSha256 -and $Matches[1] -eq $protectedSha256) { continue }
            $matched = $true
        } elseif ($target -match $ephemeralPatterns[2]) {
            $matched = $true
        }

        if ($matched) {
            $targets.Add($target)
        }
    }
}

if ($targets.Count -eq 0) {
    Write-Host "No orphaned ${productName} test entries found in Windows Credential Manager."
    exit 0
}

if (-not $Apply) {
    Write-Host "Dry run: found $($targets.Count) orphaned ${productName} test entry/entries (primary credentials untouched)."
    $previewCount = [Math]::Min(20, $targets.Count)
    for ($i = 0; $i -lt $previewCount; $i++) {
        Write-Host "  $($targets[$i])"
    }
    if ($targets.Count -gt $previewCount) {
        Write-Host "  ... and $($targets.Count - $previewCount) more"
    }
    Write-Host 'Re-run with -Apply to delete these entries.'
    exit 0
}

$deleted = 0
$failed = 0
foreach ($target in $targets) {
    & cmdkey "/delete:$target" *> $null
    if ($LASTEXITCODE -eq 0) {
        $deleted++
    } else {
        $failed++
        Write-Warning "Failed to delete credential target: $target (exit $LASTEXITCODE)"
    }
}

Write-Host "Deleted $deleted orphaned ${productName} test entry/entries from Windows Credential Manager."
if ($failed -gt 0) {
    Write-Error "$failed entry/entries could not be deleted."
    exit 1
}
