# Cutover helper (laptop): push the CURRENT gold bot state to the move-data branch of the
# PRIVATE crypto-trading-bot repo, so the Zorin desktop can pull it with
#   bash ~/bots/crypto-trading-bot/linux/get_all_bots.sh --data-only
#
# Run it only AFTER the laptop's gold supervisor and bots are stopped (see linux/MOVE.md),
# otherwise the state can change after you copy it. The gold repo itself is public, so
# no state is ever pushed there.
#   powershell -ExecutionPolicy Bypass -File C:\gbot\zorin\push_gold_state.ps1
$ErrorActionPreference = 'Stop'

if (Get-Process goldbot -ErrorAction SilentlyContinue) {
    throw 'The gold bots are still running. Stop them first (linux/MOVE.md, Part 2), then run this again.'
}

$work = Join-Path $env:TEMP 'gold-move-data'
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
git clone -q -b move-data https://github.com/1Urmomwarneduabout/crypto-trading-bot $work
if ($LASTEXITCODE -ne 0) { throw 'Could not clone the move-data branch.' }

foreach ($item in 'state', 'state_h1', 'supervisor.log') {
    $dst = Join-Path $work "gold\$item"
    if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
    Copy-Item (Join-Path 'C:\gbot' $item) $dst -Recurse
}
# The crypto paper bots' state too (stop the crypto_paper_bot task first)
$paper = Join-Path $env:USERPROFILE 'Documents\crypto-trading-bot\data'
foreach ($item in 'live', 'paper-task.log') {
    $src = Join-Path $paper $item
    $dst = Join-Path $work "crypto\data\$item"
    if (-not (Test-Path $src)) { continue }
    if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
    Copy-Item $src $dst -Recurse
}
# Never ship secrets
Get-ChildItem $work\gold, $work\crypto -Recurse -File | Where-Object { $_.Name -match '(?i)^\.env|live.*\.toml$|secret|password|\.key$' } | Remove-Item -Force

Push-Location $work
try {
    git add -A gold crypto
    git commit -q -m "Gold + paper bot state at cutover $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
    if ($LASTEXITCODE -ne 0) { 'Nothing changed since the last snapshot.'; return }
    git push -q origin move-data
    if ($LASTEXITCODE -ne 0) { throw 'Push failed.' }
    "Pushed: $(git log --oneline -1)"
    'On the desktop now run:  bash ~/bots/crypto-trading-bot/linux/get_all_bots.sh --data-only'
} finally {
    Pop-Location
}
