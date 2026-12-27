# CashModLoader

A tiny automatic mod installer (loader) for **Cash Cleaner Simulator** (Unreal Engine + UE4SS). Instead of copying files into `~mods`, `LogicMods` and `ue4ss\Mods` by hand, drop a downloaded mod archive into `CashModLoader\Inbox` (or drag it onto `CashModLoader.exe`), double-click `CashModLoader.exe`, and the loader unpacks and places everything itself.

- Lua/C++ UE4SS mods (`Scripts\main.lua` or `mod.json`) → `Cash Cleaner Simulator\CashCleanerSimulator\Binaries\Win64\ue4ss\Mods\<name>\` with `enabled.txt` created automatically.
- Pak mods (`.pak` / `.utoc` / `.ucas`) → `Content\Paks\~mods\`, or `LogicMods` when the path/name says so.
- Archives that already mirror the game tree → copied to the exact matching paths.
- Re-running is safe: identical files are skipped; overwritten files are backed up to `_backups\<timestamp>\`.
- User-edited configs (`config.lua`, `*.ini`, `*.cfg`, `*.conf`, `*.toml`) are kept; the new default arrives next to them as `*.new`.
- Never touches game executables, `UE4SS.dll`, `dwmapi.dll`, `UE4SS-settings.ini` or UE4SS bundled mods (`BPModLoaderMod`, `shared`, `Keybinds`, ...).

## Usage

1. Close the game.
2. Put the downloaded archive (`.zip`, `.7z`, `.rar`, `.tar`, `.gz`, `.tgz`) or an extracted mod folder into `CashModLoader\Inbox`.
3. Double-click `CashModLoader.exe` (it must stay next to `CashModLoader.ps1`).
4. Press any key when it finishes, then launch the game.

Exit codes: `0` — all sources processed (or Inbox empty); `1` — game not found; `2` — at least one source failed (see `loader.log`). Requires Windows PowerShell 5.1 (built into Windows). `.rar` extraction uses installed WinRAR; `.zip/.7z/.tar` use the bundled Windows `tar.exe`.

## Tests

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-CashModLoader.ps1
```

Runs the loader as separate processes on throwaway mock game folders. Expected: `RESULT: 82 passed, 0 failed`. Full Russian documentation is in [README.md](README.md); design notes live in `docs/`.

MIT License — see [LICENSE](LICENSE).
