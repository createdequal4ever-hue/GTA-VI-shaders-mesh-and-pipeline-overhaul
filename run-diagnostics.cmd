@echo off
setlocal EnableExtensions DisableDelayedExpansion
if not defined VICTORY_GAME_DIR set "VICTORY_GAME_DIR=D:\New folder (2)\GTA6.Xbox.v1.0.2.1-CYBERLEEK"
if not exist "%VICTORY_GAME_DIR%\game_scarlett_master.exe" (
  echo Set VICTORY_GAME_DIR to your dump folder. 1>&2
  exit /b 2
)
set "runner=%~dp0target\diag\victory.exe"
if not exist "%runner%" (
  echo Build first: cargo build --profile diag -p victory --features diagnostics 1>&2
  exit /b 2
)
:: Base switches (same as optimized)
set "VICTORY_AMBIENT_AIR=1.5"
set "VICTORY_CACHE_DIR=%LOCALAPPDATA%\VIctory\cache"
set "VICTORY_TEXTURE_NO_WAIT=1"
set "VICTORY_RELAY=2"
set "VICTORY_WIDE_BACK=1"
set "VICTORY_CARD_REHASH_RUNS=1"
set "VICTORY_JOIN_COPIES=1"
set "VICTORY_CARD_STEPS=2"
set "VICTORY_INDIRECT_WINDOW=1"
set "VICTORY_INDIRECT_BATCH=2"
set "VICTORY_MAP_THREADS=1"
set "VICTORY_CARD_AWAKE=1"
set "VICTORY_SHOW_AFTER=1"
set "VICTORY_AMBIENT=0.8"
set "VICTORY_THIN=1"
set "VICTORY_JOIN_PARTS=8"
set "VICTORY_UPLOAD_AHEAD=1"
set "VICTORY_LOG=info"
:: Optimized memory
set "VICTORY_DISPLAY_MODE=1920x1080"
set "VICTORY_CARD_ROOM_FOR_TARGETS_MB=1536"
set "VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS=5000"
set "VICTORY_TEXTURE_ROOM_PERCENT=90"
set "VICTORY_LEVELS_ON_DEMAND=1"
set "VICTORY_TEXTURES_IN_PC=0"
set "VICTORY_VRAM_BUDGET_MB=2520"
:: Diagnostics
set "VICTORY_GPU_TIMING=1"
set "VICTORY_DUMP_TARGETS=1"
set "VICTORY_SETTINGS_DUMP=%TEMP%\settings-dump.txt"
set "VICTORY_CAPTURE_FRAMES=2"
"%runner%" run "%VICTORY_GAME_DIR%\game_scarlett_master.exe" --console series-s --execute
exit /b %errorlevel%"