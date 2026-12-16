# Installs or updates Mopsy for the current user on Windows, no administrator rights needed:
#
#   irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
#
# Downloads the latest release's Windows zip, checks it against its .sha256, and runs `mopsy setup --yes` from it,
# which copies Mopsy to %LOCALAPPDATA%\Programs\Mopsy, puts it on your PATH, adds a Start menu entry, starts the
# tray at sign-in and starts it now. `mopsy remove --yes` undoes it.
#
# $env:MOPSY_ZIP = 'C:\...\mopsy-<version>-windows-x86_64.zip' installs that zip instead (its .sha256 next to it).
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Windows PowerShell 5.1 may still default to TLS 1.0, which GitHub refuses.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072

$work = Join-Path $env:TEMP ('mopsy-install-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work | Out-Null
try {
    if ($env:MOPSY_ZIP) {
        $zip = $env:MOPSY_ZIP
        $sums = "$zip.sha256"
    } else {
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/BradZhone/mopsy/releases/latest' -Headers @{ 'User-Agent' = 'mopsy-install' }
        $asset = $release.assets | Where-Object { $_.name -like 'mopsy-*-windows-x86_64.zip' } | Select-Object -First 1
        $sum = $release.assets | Where-Object { $asset -and $_.name -eq "$($asset.name).sha256" } | Select-Object -First 1
        if (-not $asset -or -not $sum) { throw "Release $($release.tag_name) has no Windows build." }
        Write-Host "Downloading $($asset.name)"
        $zip = Join-Path $work $asset.name
        $sums = "$zip.sha256"
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing
        Invoke-WebRequest -Uri $sum.browser_download_url -OutFile $sums -UseBasicParsing
    }
    $want = ((Get-Content -Raw $sums).Trim() -split '\s+')[0].ToLower()
    $got = (Get-FileHash -Algorithm SHA256 $zip).Hash.ToLower()
    if ($want -ne $got) { throw "SHA-256 doesn't match ($got, expected $want); nothing was installed." }
    Expand-Archive -Path $zip -DestinationPath (Join-Path $work 'x') -Force
    $exe = Get-ChildItem -Path (Join-Path $work 'x') -Recurse -Filter mopsy.exe | Select-Object -First 1
    if (-not $exe) { throw 'The zip has no mopsy.exe.' }
    & $exe.FullName setup --yes
    if ($LASTEXITCODE -ne 0) { throw "mopsy setup failed (exit code $LASTEXITCODE)." }
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
