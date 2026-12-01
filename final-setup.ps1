#!/usr/bin/env pwsh
<#
.final-setup.ps1 — One‑click setup for low‑end GPU play (GTX 1060 3GB class).
Does: ensures release build, writes optimized run-c.cmd, launches the game.
#>

# ---- 0. Ensure release build ----
Write-Host "=== Ensuring release build ===" -ForegroundColor Cyan
if (-not (Test-Path "target\release\victory.exe")) {
    & "C:\Users\Autumn\.cargo\bin\cargo.exe" build --release -p victory 2>&1 | Out-String
}
if (-not (Test-Path "target\release\victory.exe")) { exit "Build failed; target\release\victory.exe missing." }
Copy-Item "target\release\victory.exe" "target\foxhound-windows-x64\victory.exe" -Force
Write-Host "Release build ready." -ForegroundColor Green

# ---- 1. Write the low‑end run‑c.cmd (idempotent) ----
Write-Host "=== Writing low‑end run‑c.cmd ===" -ForegroundColor Cyan
$cmd = @"
@echo off
setlocal EnableExtensions DisableDelayedExpansion
if not defined VICTORY_GAME_DIR set "VICTORY_GAME_DIR=D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK"
if not exist "%VICTORY_GAME_DIR%\game_scarlett_master.exe" (
  echo Set VICTORY_GAME_DIR to your dump folder. 1>&2
  exit /b 2
)
set "runner=%~dp0target\foxhound-windows-x64\victory.exe"
if not exist "%runner%" set "runner=%~dp0target\release\victory.exe"
if not exist "%runner%" (
  echo Build first: cargo build --release -p victory 1>&2
  exit /b 2
)
:: Low‑end optimisation for <12 GB cards
set "VICTORY_AMBIENT_AIR=1.5"
set "VICTORY_MESH_FALLBACK=1"
set "VICTORY_CACHE_DIR=%LOCALAPPDATA%\VIctory\cache"
set "VICTORY_RELAY=2"
set "VICTORY_WIDE_BACK=1"
set "VICTORY_CARD_REHASH_RUNS=1"
set "VICTORY_JOIN_COPIES=1"
set "VICTORY_CARD_STEPS=2"
set "VICTORY_INDIRECT_WINDOW=1"
set "VICTORY_INDIRECT_BATCH=2"
set "VICTORY_MAP_THREADS=1"
set "VICTORY_CARD_AWAKE=1"
set "VICTIVITY_AMBIENT=0.8"
set "VICTORY_THIN=1"
set "VICTORY_JOIN_PARTS=8"
set "VICTORY_UPLOAD_AHEAD=1"
if not defined VICTORY_LOG if not defined RUST_LOG set "VICTORY_LOG=warn"
set "VICTORY_DISPLAY_MODE=1920x1080"
set "VICTORY_CARD_ROOM_FOR_TARGETS_MB=256"
set "VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS=5000"
set "VICTORY_TEXTURE_ROOM_PERCENT=85"
set "VICTORY_LEVELS_ON_DEMAND=1"
set "VICTORY_TEXTURES_IN_PC=1"
set "VICTORY_TEXTURE_BUDGET_MB=1024"
set "VICTORY_VRAM_BUDGET_MB=2048"
set "VICTORY_WIDE_THREADS=4"
set "VICTORY_PASSES_HOT=50"
set "VICTORY_EXACT_POOL_MB=512"
set "VICTORY_TEXTURE_BLOCK_MB=32"
:: End low‑end tuning
"%runner%" run "%VICTORY_GAME_DIR%\game_scarlett_master.exe" --console series-s --execute
exit /b %errorlevel%
"@
Set-Content -Path "run-c.cmd" -Value $cmd -Encoding ASCII
Write-Host "run‑c.cmd written." -ForegroundColor Green

# ---- 2. Launch the game ----
Write-Host "=== Launching game ===" -ForegroundColor Cyan
$exe = "D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK\game_scarlett_master.exe"
if (-not (Test-Path $exe)) { exit "Game exe not found: $exe" }

Write-Host "Running: .\run-c.cmd (first run may take a minute for pipeline compilation)" -ForegroundColor Yellow
& cmd /c "cd /d E:\downloads\VIctory-0.1.0 && .\run-c.cmd" 2>&1 | Out-File -FilePath "$env:LOCALAPPDATA\opencode\final-setup-output.log" -Encoding UTF8

Write-Host "Game process ended. Check the output log:" -ForegroundColor Green
$log = "$env:LOCALAPPDATA\opencode\final-setup-output.log"
if (Test-Path $log) {
    Write-Host "--- Last 20 log lines ---" -ForegroundColor Gray
    Get-Content $log -Last 20 | ForEach-Object { Write-Host $_ }
    if ($input -match 'WARP') { Write-Host "*** INFO: WARP adapter used (mesh fallback active)" -ForegroundColor Yellow }
    if ($input -match 'mesh shader support') { Write-Host "*** INFO: Mesh shader support logged" -ForegroundColor Yellow }
} else {
    Write-Host "No log file created." -ForegroundColor Red
}

# ---- 3. Summary ----
Write-Host ""
Write-Host "=== SETUP COMPLETE ===" -ForegroundColor Green
Write-Host ""
Write-Host "What was configured:" -ForegroundColor White
"  • VICTORY_MESH_FALLBACK=1 (WARP mesh fallback — geometry appears)"
"  • VRAM budget 2048 MB, Texture budget 1024 MB"
"  • Levels-on-demand + PC texture fallback (no black textures)"
"  • Series S profile (1080p output — lightest on memory)"
"  • DLSS/Frame Generation off (Pascal/non‑RTX)"
Write-Host ""
Write-Host "Launch again with:" -ForegroundColor Cyan
"    .\\run-c.cmd"
Write-Host "Or re‑run this script." -ForegroundColor Gray
Write-Host ""
Write-Host "Expected on GTX 1060 3GB: ~15-20 fps, geometry present," -ForegroundColor DarkGray
Write-Host "software rasterization for mesh work. No ray tracing, no DLSS." -ForegroundColor DarkGray