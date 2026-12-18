param(
    [Parameter(Mandatory = $true)][string]$ReleaseDir,
    [Parameter(Mandatory = $true)][string]$RootDir,
    [Parameter(Mandatory = $true)][string]$BuildName,
    [Parameter(Mandatory = $true)][string]$BuildCode,
    [Parameter(Mandatory = $true)][string]$PrevFull,
    [Parameter(Mandatory = $true)][string]$SigningMode,
    [Parameter(Mandatory = $true)][string]$TargetAbi
)

$ErrorActionPreference = 'Stop'

$timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')
$gitSha = 'unknown'
$gitBranch = 'unknown'
$commits = @()
try {
    Push-Location $RootDir
    $shaOut = git rev-parse --short HEAD 2>$null
    if ($LASTEXITCODE -eq 0 -and $shaOut) { $gitSha = ($shaOut | Select-Object -First 1).Trim() }
    $branchOut = git rev-parse --abbrev-ref HEAD 2>$null
    if ($LASTEXITCODE -eq 0 -and $branchOut) { $gitBranch = ($branchOut | Select-Object -First 1).Trim() }
    $logOut = git log -n 10 --pretty=format:'- %h %s' 2>$null
    if ($LASTEXITCODE -eq 0 -and $logOut) { $commits = @($logOut) }
} finally {
    Pop-Location -ErrorAction SilentlyContinue
}

$files = @(
    Get-ChildItem -Path $ReleaseDir -Recurse -File |
        Where-Object { $_.Name -ne 'RELEASE.md' -and $_.Name -ne 'SHA256SUMS.txt' } |
        Sort-Object FullName
)

$sumLines = @()
$rows = @()
foreach ($f in $files) {
    $relPath = $f.FullName.Substring($ReleaseDir.Length + 1).Replace('\', '/')
    $hash = (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $mb = [math]::Round($f.Length / 1MB, 2)
    $sumLines += "$hash  $relPath"
    $rows += "| ``$relPath`` | $mb MB ($($f.Length) bytes) | ``$hash`` |"
}

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText(
    (Join-Path $ReleaseDir 'SHA256SUMS.txt'),
    (($sumLines -join "`n") + "`n"),
    $utf8NoBom
)

$md = @(
    "# ReplyX v$BuildName (Build $BuildCode)"
    ''
    "- **Version**: ``$BuildName+$BuildCode``"
    "- **Previous version**: ``$PrevFull``"
    "- **Built at**: $timestamp"
    "- **Git**: ``$gitBranch`` @ ``$gitSha``"
    "- **Signing**: $SigningMode"
    "- **Primary device ABI**: ``$TargetAbi``"
    ''
    '## Artifacts'
    ''
    '| File | Size | SHA-256 |'
    '|---|---|---|'
)
$md += $rows
$md += ''
$md += '## Recent Commits'
$md += ''
if ($commits.Count -gt 0) { $md += $commits } else { $md += '- Git history unavailable' }
$md += ''
$md += '## Verification & Install'
$md += ''
$md += '```bash'
$md += "adb install -r releases/build-v$BuildName/apk/ReplyX-v$BuildName.apk"
$md += '```'

[System.IO.File]::WriteAllText(
    (Join-Path $ReleaseDir 'RELEASE.md'),
    (($md -join "`n") + "`n"),
    $utf8NoBom
)
