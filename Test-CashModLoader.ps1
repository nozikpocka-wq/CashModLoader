# Self-check for CashModLoader. Runs the loader as a separate Windows PowerShell process
# against throwaway mock game folders. Usage: powershell -NoProfile -ExecutionPolicy Bypass -File Test-CashModLoader.ps1
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$loader = Join-Path $here 'CashModLoader.ps1'
$script:pass = 0
$script:fail = 0
$script:lastOut = ''
$tar = Join-Path $env:SystemRoot 'System32\tar.exe'

function Check([bool]$Condition, [string]$Name) {
    if ($Condition) { $script:pass++; Write-Host "PASS  $Name" -ForegroundColor Green }
    else { $script:fail++; Write-Host "FAIL  $Name" -ForegroundColor Red; Write-Host ("      loader output: " + ($script:lastOut -replace '\r?\n', ' | ')) -ForegroundColor DarkYellow }
}

function New-Mock {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('cml_test_' + [guid]::NewGuid().ToString('N'))
    $bin = Join-Path $dir 'Cash Cleaner Simulator\CashCleanerSimulator\Binaries\Win64'
    New-Item -ItemType Directory -Path $bin -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $bin 'CashCleanerSim-Win64-Shipping.exe'), 'mock')
    New-Item -ItemType Directory -Path (Join-Path $bin 'ue4ss\Mods') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $dir 'inbox') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $dir 'state') -Force | Out-Null
    return $dir
}
function Get-GameDir([string]$Mock) { return (Join-Path $Mock 'Cash Cleaner Simulator\CashCleanerSimulator') }
function Get-ModsDir([string]$Mock) { return (Join-Path (Get-GameDir $Mock) 'Binaries\Win64\ue4ss\Mods') }
function Get-PaksDir([string]$Mock) { return (Join-Path (Get-GameDir $Mock) 'Content\Paks') }

function Invoke-Loader([string]$Mock, [string[]]$Extra = @()) {
    $pl = Join-Path $Mock 'state'
    $ErrorActionPreference = 'Continue'
    $script:lastOut = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $loader -GameRoot $Mock -Inbox (Join-Path $Mock 'inbox') -StateDir $pl @Extra 2>&1 | Out-String)
    return $LASTEXITCODE
}

function New-Zip([string]$SourceDir, [string]$ZipPath, [string]$Item = '*') {
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    & $tar -a -cf $ZipPath -C $SourceDir $Item | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "tar failed to create $ZipPath" }
}
function Add-File([string]$Path, [string]$Text) {
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    [IO.File]::WriteAllText($Path, $Text)
}

$mocks = New-Object System.Collections.ArrayList
try {
    # --- Task 1: plain UE4SS Lua mod zip ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'MyCounter\Scripts\main.lua') "print('hi')"
    Add-File (Join-Path $src 'MyCounter\Scripts\helper.lua') "return 1"
    Add-File (Join-Path $src 'MyCounter\README.txt') "readme"
    New-Zip $src (Join-Path $m 'inbox\MyCounter-1.2.zip') 'MyCounter'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T1 exit code 0 for a Lua mod zip'
    $installed = Join-Path (Get-ModsDir $m) 'MyCounter'
    Check (Test-Path -LiteralPath (Join-Path $installed 'Scripts\main.lua')) 'T1 Scripts/main.lua installed into ue4ss\Mods\MyCounter'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $installed 'Scripts\helper.lua') -ErrorAction SilentlyContinue) -eq 'return 1') 'T1 helper.lua installed with content'
    Check (Test-Path -LiteralPath (Join-Path $installed 'README.txt')) 'T1 README.txt of the mod installed'
    Check (Test-Path -LiteralPath (Join-Path $installed 'enabled.txt')) 'T1 enabled.txt created for the Lua mod'
    Check ((Get-Item -LiteralPath (Join-Path $installed 'enabled.txt') -ErrorAction SilentlyContinue).Length -eq 0) 'T1 enabled.txt is empty'
    Check (-not (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'Scripts'))) 'T1 nothing leaked to the Mods root'

    # --- Task 2: pak trio at zip root ---
    $src = Join-Path $m 'src2'
    Add-File (Join-Path $src 'DemoMod_P.pak') 'pak'
    Add-File (Join-Path $src 'DemoMod_P.ucas') 'ucas'
    Add-File (Join-Path $src 'DemoMod_P.utoc') 'utoc'
    Add-File (Join-Path $src 'readme.txt') 'readme'
    New-Zip $src (Join-Path $m 'inbox\DemoMod.zip')
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T2 exit code 0 for a pak mod zip'
    $paks = Get-PaksDir $m
    Check (Test-Path -LiteralPath (Join-Path $paks '~mods\DemoMod_P.pak')) 'T2 .pak goes to ~mods'
    Check (Test-Path -LiteralPath (Join-Path $paks '~mods\DemoMod_P.ucas')) 'T2 .ucas goes to ~mods'
    Check (Test-Path -LiteralPath (Join-Path $paks '~mods\DemoMod_P.utoc')) 'T2 .utoc goes to ~mods'
    Check (-not (Test-Path -LiteralPath (Join-Path $paks '~mods\readme.txt'))) 'T2 stray readme is not copied'
    Check (-not (Test-Path -LiteralPath (Join-Path $m 'inbox\DemoMod.zip.installed'))) 'T2 archive stays in inbox'

    # --- Task 2b: LogicMods folder in flat archive ---
    $src = Join-Path $m 'src3'
    Add-File (Join-Path $src 'LogicMods\Logic_P.pak') 'pak'
    Add-File (Join-Path $src 'LogicMods\Logic_P.utoc') 'utoc'
    New-Zip $src (Join-Path $m 'inbox\LogicMod.zip') '*'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T2b exit code 0 for a LogicMods archive'
    Check (Test-Path -LiteralPath (Join-Path $paks 'LogicMods\Logic_P.pak')) 'T2b LogicMods pak goes to LogicMods'
    Check (Test-Path -LiteralPath (Join-Path $paks 'LogicMods\Logic_P.utoc')) 'T2b LogicMods utoc goes to LogicMods'

    # --- Task 3a: archive with the game folder structure ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'src'
    $tree = Join-Path $src 'CashCleanerSimulator'
    Add-File (Join-Path $tree 'Binaries\Win64\ue4ss\Mods\DemoLua\Scripts\main.lua') "print('demo')"
    Add-File (Join-Path $tree 'Binaries\Win64\ue4ss\Mods\DemoLua\data\values.ini') "a=1"
    Add-File (Join-Path $tree 'Content\Paks\~mods\Struct_P.pak') 'pak'
    Add-File (Join-Path $tree 'Content\Paks\~mods\Struct_P.utoc') 'utoc'
    Add-File (Join-Path $tree 'Content\Paks\~mods\Struct_P.ucas') 'ucas'
    Add-File (Join-Path $tree 'Content\Paks\LogicMods\StructLogic_P.pak') 'lpak'
    Add-File (Join-Path $tree 'Content\Paks\CashCleanerSimulator-Windows.pak') 'game-pak-must-not-be-copied'
    Add-File (Join-Path $tree 'Content\Paks\readme_asset.txt') 'junk'
    Add-File (Join-Path $src 'README.txt') 'root readme'
    New-Zip $src (Join-Path $m 'inbox\StructuredPack.zip') 'CashCleanerSimulator'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3a exit code 0 for a structured archive'
    $md = Join-Path (Get-ModsDir $m) 'DemoLua'
    Check (Test-Path -LiteralPath (Join-Path $md 'Scripts\main.lua')) 'T3a structured Lua mod lands in ue4ss\Mods\DemoLua'
    Check (Test-Path -LiteralPath (Join-Path $md 'data\values.ini')) 'T3a structured Lua mod keeps its data files'
    Check (Test-Path -LiteralPath (Join-Path $md 'enabled.txt')) 'T3a enabled.txt created for structured Lua mod'
    Check (Test-Path -LiteralPath (Join-Path (Get-PaksDir $m) '~mods\Struct_P.pak')) 'T3a structured ~mods pak copied'
    Check (Test-Path -LiteralPath (Join-Path (Get-PaksDir $m) '~mods\Struct_P.ucas')) 'T3a structured ~mods ucas copied'
    Check (Test-Path -LiteralPath (Join-Path (Get-PaksDir $m) 'LogicMods\StructLogic_P.pak')) 'T3a structured LogicMods pak copied'
    Check (-not (Test-Path -LiteralPath (Join-Path (Get-PaksDir $m) 'CashCleanerSimulator-Windows.pak'))) 'T3a base-game pak from archive is NOT copied'
    Check (-not (Test-Path -LiteralPath (Join-Path (Get-PaksDir $m) '~mods\CashCleanerSimulator-Windows.pak'))) 'T3a base-game pak from archive is NOT copied into ~mods either'
    Check (-not (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'CashCleanerSimulator'))) 'T3a outer CashCleanerSimulator folder not duplicated in Mods'
    Check (-not (Test-Path -LiteralPath (Join-Path $m 'CashCleanerSimulator'))) 'T3a nothing written to mock root by mistake'

    # --- Task 3b: dropped folder instead of archive ---
    $m = New-Mock; [void]$mocks.Add($m)
    $folder = Join-Path $m 'inbox\DroppedMod'
    Add-File (Join-Path $folder 'Scripts\main.lua') "print('dropped')"
    Add-File (Join-Path $folder 'modinfo.lua') "return {}"
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3b exit code 0 for a dropped folder'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'DroppedMod\Scripts\main.lua')) 'T3b dropped folder installed as ue4ss\Mods\DroppedMod'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'DroppedMod\enabled.txt')) 'T3b enabled.txt created for dropped folder'
    Check (Test-Path -LiteralPath (Join-Path $folder 'Scripts\main.lua')) 'T3b source folder in inbox left intact'

    # --- Task 3c: update backs up old files and keeps runtime state ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'v1'
    Add-File (Join-Path $src 'UpMod\Scripts\main.lua') 'v1-main'
    Add-File (Join-Path $src 'UpMod\Scripts\config.lua') 'cfg-v1'
    Add-File (Join-Path $src 'UpMod\README.txt') 'readme-v1'
    $zip = Join-Path $m 'inbox\UpMod.zip'
    New-Zip $src $zip 'UpMod'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3c first install exit code 0'
    $inst = Join-Path (Get-ModsDir $m) 'UpMod'
    Add-File (Join-Path $inst 'denomination-selections.tsv') 'my-state'
    Remove-Item -LiteralPath $zip -Force
    $src2 = Join-Path $m 'v2'
    Add-File (Join-Path $src2 'UpMod\Scripts\main.lua') 'v2-main'
    Add-File (Join-Path $src2 'UpMod\Scripts\config.lua') 'cfg-v1'
    Add-File (Join-Path $src2 'UpMod\README.txt') 'readme-v2'
    New-Zip $src2 $zip 'UpMod'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3c update exit code 0'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'Scripts\main.lua')) -eq 'v2-main') 'T3c changed main.lua is updated'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'README.txt')) -eq 'readme-v2') 'T3c changed README is updated'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'denomination-selections.tsv') -ErrorAction SilentlyContinue) -eq 'my-state') 'T3c runtime state file in mod folder is preserved'
    Check (Test-Path -LiteralPath (Join-Path $inst 'enabled.txt')) 'T3c enabled.txt still present after update'
    $backups = @(Get-ChildItem -LiteralPath (Join-Path $m 'state\_backups') -Recurse -File -ErrorAction SilentlyContinue)
    $bakMain = @($backups | Where-Object { $_.FullName -like '*UpMod\Scripts\main.lua' })
    Check ($bakMain.Count -eq 1 -and (Get-Content -Raw -LiteralPath $bakMain[0].FullName) -eq 'v1-main') 'T3c backup contains the previous main.lua'
    Check (@($backups | Where-Object { $_.FullName -like '*config.lua' }).Count -eq 0) 'T3c unchanged file is not backed up again'
    Check (@($backups | Where-Object { $_.FullName -like '*denomination-selections.tsv' }).Count -eq 0) 'T3c runtime state file is not overwritten or backed up'

    # --- Task 3e: mixed archive - structured pak AND flat heuristic mod in one zip ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'CashCleanerSimulator\Content\Paks\~mods\Mix_P.pak') 'mix-pak'
    Add-File (Join-Path $src 'MixLua\Scripts\main.lua') 'mix-lua'
    New-Zip $src (Join-Path $m 'inbox\Mixed.zip') '*'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3e mixed archive exit code 0'
    Check (Test-Path -LiteralPath (Join-Path (Get-PaksDir $m) '~mods\Mix_P.pak')) 'T3e structured pak part of mixed archive installed'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'MixLua\Scripts\main.lua')) 'T3e flat Lua mod part of mixed archive is NOT dropped'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'MixLua\enabled.txt')) 'T3e mixed archive Lua mod enabled'

    # --- Task 3f: update keeps user-edited config files shipped in the archive ---
    $m = New-Mock; [void]$mocks.Add($m)
    $zip = Join-Path $m 'inbox\CfgMod.zip'
    $src = Join-Path $m 'v1'
    Add-File (Join-Path $src 'CfgMod\Scripts\main.lua') 'main-v1'
    Add-File (Join-Path $src 'CfgMod\Scripts\config.lua') 'default-v1'
    Add-File (Join-Path $src 'CfgMod\cashphone.ini') 'ini-v1'
    New-Zip $src $zip 'CfgMod'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3f first install exit code 0'
    $inst = Join-Path (Get-ModsDir $m) 'CfgMod'
    Check (((Get-Content -Raw -LiteralPath (Join-Path $inst 'Scripts\config.lua')) -eq 'default-v1') -and ((Get-Content -Raw -LiteralPath (Join-Path $inst 'cashphone.ini')) -eq 'ini-v1')) 'T3f first install copies shipped configs'
    Add-File (Join-Path $inst 'Scripts\config.lua') 'user-edited-config'
    Add-File (Join-Path $inst 'cashphone.ini') 'user-edited-ini'
    Remove-Item -LiteralPath $zip -Force
    $src2 = Join-Path $m 'v2'
    Add-File (Join-Path $src2 'CfgMod\Scripts\main.lua') 'main-v2'
    Add-File (Join-Path $src2 'CfgMod\Scripts\config.lua') 'default-v2'
    Add-File (Join-Path $src2 'CfgMod\cashphone.ini') 'ini-v2'
    New-Zip $src2 $zip 'CfgMod'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T3f update exit code 0'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'Scripts\main.lua')) -eq 'main-v2') 'T3f update still updates main.lua'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'Scripts\config.lua')) -eq 'user-edited-config') 'T3f user-edited config.lua is preserved on update'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'cashphone.ini')) -eq 'user-edited-ini') 'T3f user-edited cashphone.ini is preserved on update'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'Scripts\config.lua.new') -ErrorAction SilentlyContinue) -eq 'default-v2') 'T3f new default config.lua is provided as config.lua.new'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $inst 'cashphone.ini.new') -ErrorAction SilentlyContinue) -eq 'ini-v2') 'T3f new default cashphone.ini is provided as cashphone.ini.new'

    # --- Task 3d: identical reinstall is a no-op ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'SameMod\Scripts\main.lua') 'same'
    New-Zip $src (Join-Path $m 'inbox\SameMod.zip') 'SameMod'
    $code1 = Invoke-Loader $m
    $before = (Get-Item -LiteralPath (Join-Path (Get-ModsDir $m) 'SameMod\Scripts\main.lua')).LastWriteTimeUtc
    Start-Sleep -Milliseconds 1100
    $code2 = Invoke-Loader $m
    $after = (Get-Item -LiteralPath (Join-Path (Get-ModsDir $m) 'SameMod\Scripts\main.lua')).LastWriteTimeUtc
    Check ($code1 -eq 0 -and $code2 -eq 0) 'T3d both runs exit 0'
    Check ($before -eq $after) 'T3d identical file is not rewritten'
    Check (-not (Test-Path -LiteralPath (Join-Path $m 'state\_backups'))) 'T3d no backup folder for identical reinstall'

    # --- Task 4a: loader binaries are never overwritten ---
    $m = New-Mock; [void]$mocks.Add($m)
    $bin = Join-Path (Get-GameDir $m) 'Binaries\Win64'
    Add-File (Join-Path $bin 'ue4ss\UE4SS.dll') 'original-ue4ss'
    Add-File (Join-Path $bin 'dwmapi.dll') 'original-proxy'
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'CashCleanerSimulator\Binaries\Win64\ue4ss\UE4SS.dll') 'evil'
    Add-File (Join-Path $src 'CashCleanerSimulator\Binaries\Win64\ue4ss\UE4SS-settings.ini') 'evil'
    Add-File (Join-Path $src 'CashCleanerSimulator\Binaries\Win64\dwmapi.dll') 'evil'
    Add-File (Join-Path $src 'CashCleanerSimulator\Binaries\Win64\CashCleanerSim-Win64-Shipping.exe') 'evil'
    Add-File (Join-Path $src 'Cash Cleaner Simulator\CashCleanerSimulator\Binaries\Win64\UE4SS.dll') 'evil'
    New-Zip $src (Join-Path $m 'inbox\LoaderBundle.zip') '*'
    $code = Invoke-Loader $m
    Check ($code -eq 2) 'T4a archive that only targets loader/game files is rejected with exit code 2'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $bin 'ue4ss\UE4SS.dll')) -eq 'original-ue4ss') 'T4a UE4SS.dll untouched'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $bin 'dwmapi.dll')) -eq 'original-proxy') 'T4a dwmapi.dll untouched'
    Check (-not (Test-Path -LiteralPath (Join-Path $bin 'ue4ss\UE4SS-settings.ini'))) 'T4a UE4SS-settings.ini not created'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $bin 'CashCleanerSim-Win64-Shipping.exe')) -eq 'mock') 'T4a game exe untouched'

    # --- Task 4e: UE4SS bundled mods are never overwritten ---
    $m = New-Mock; [void]$mocks.Add($m)
    $modsDir = Get-ModsDir $m
    Add-File (Join-Path $modsDir 'BPModLoaderMod\Scripts\main.lua') 'original-bpmodloader'
    Add-File (Join-Path $modsDir 'shared\Scripts\main.lua') 'original-shared'
    $src = Join-Path $m 'src'
    $tree = Join-Path $src 'CashCleanerSimulator\Binaries\Win64\ue4ss\Mods'
    Add-File (Join-Path $tree 'BPModLoaderMod\Scripts\main.lua') 'evil'
    Add-File (Join-Path $tree 'BPModLoaderMod\enabled.txt') 'evil'
    Add-File (Join-Path $tree 'shared\Scripts\main.lua') 'evil'
    Add-File (Join-Path $tree 'UserMod\Scripts\main.lua') 'user-mod'
    New-Zip $src (Join-Path $m 'inbox\Tricky.zip') 'CashCleanerSimulator'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T4e archive with bundled mods plus a user mod exits 0'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $modsDir 'BPModLoaderMod\Scripts\main.lua')) -eq 'original-bpmodloader') 'T4e bundled BPModLoaderMod untouched'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $modsDir 'shared\Scripts\main.lua')) -eq 'original-shared') 'T4e bundled shared untouched'
    Check (-not (Test-Path -LiteralPath (Join-Path $modsDir 'BPModLoaderMod\enabled.txt'))) 'T4e no enabled.txt injected into bundled mod'
    Check (Test-Path -LiteralPath (Join-Path $modsDir 'UserMod\Scripts\main.lua')) 'T4e user mod from the same archive still installed'
    Check (Test-Path -LiteralPath (Join-Path $modsDir 'UserMod\enabled.txt')) 'T4e user mod enabled'
    Remove-Item -LiteralPath (Join-Path $m 'inbox\Tricky.zip') -Force
    $src2 = Join-Path $m 'src2'
    Add-File (Join-Path $src2 'CashCleanerSimulator\Binaries\Win64\ue4ss\Mods\Keybinds\Scripts\main.lua') 'evil'
    New-Zip $src2 (Join-Path $m 'inbox\OnlyBundled.zip') 'CashCleanerSimulator'
    $code = Invoke-Loader $m
    Check ($code -eq 2) 'T4e archive targeting only bundled mods exits 2'
    Check ((Get-Content -Raw -LiteralPath (Join-Path $modsDir 'Keybinds\Scripts\main.lua') -ErrorAction SilentlyContinue) -ne 'evil') 'T4e bundled Keybinds not overwritten'

    # --- Task 4b: unrecognized archive fails loudly, empty inbox succeeds ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'notes\readme.txt') 'nothing useful'
    New-Zip $src (Join-Path $m 'inbox\Unknown.zip') '*'
    $code = Invoke-Loader $m
    Check ($code -eq 2) 'T4b unrecognized archive exits with code 2'
    Check (@(Get-ChildItem -LiteralPath (Get-ModsDir $m) -Force).Count -eq 0) 'T4b nothing installed from unknown archive'
    Check (-not (Test-Path -LiteralPath (Get-PaksDir $m))) 'T4b no pak folder created for unknown archive'
    Remove-Item -LiteralPath (Join-Path $m 'inbox\Unknown.zip') -Force
    Add-File (Join-Path $m 'inbox\readme.txt') 'instructions'
    $code = Invoke-Loader $m
    Check ($code -eq 0) 'T4b empty inbox (only readme.txt) exits with code 0'
    Check (Test-Path -LiteralPath (Join-Path $m 'state\loader.log')) 'T4b loader.log written to state dir'

    # --- Task 4c: nonexistent game root fails with code 1 ---
    $m = New-Mock; [void]$mocks.Add($m)
    $bad = Join-Path $m 'not-a-game'
    New-Item -ItemType Directory -Path $bad -Force | Out-Null
    $ErrorActionPreference = 'Continue'
    $script:lastOut = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $loader -GameRoot $bad -Inbox (Join-Path $m 'inbox') -StateDir (Join-Path $m 'state') 2>&1 | Out-String)
    $code = $LASTEXITCODE
    Check ($code -eq 1) 'T4c bad game root exits with code 1'

    # --- Task 4d: drag-and-drop style positional path argument ---
    $m = New-Mock; [void]$mocks.Add($m)
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'DragMod\Scripts\main.lua') 'drag'
    $dragZip = Join-Path $m 'DropMe.zip'
    New-Zip $src $dragZip 'DragMod'
    $ErrorActionPreference = 'Continue'
    $script:lastOut = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $loader -GameRoot $m -Inbox (Join-Path $m 'inbox') -StateDir (Join-Path $m 'state') $dragZip 2>&1 | Out-String)
    $code = $LASTEXITCODE
    Check ($code -eq 0 -and (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'DragMod\Scripts\main.lua'))) 'T4d archive passed as positional argument is installed'
    Check (@(Get-ChildItem -LiteralPath (Join-Path $m 'inbox') -Force).Count -eq 0) 'T4d inbox not scanned when explicit path is passed'

    # --- Task 4f: real .cmd wrapper, dragged folder with trailing backslash + zip with & and parentheses ---
    $m = New-Mock; [void]$mocks.Add($m)
    $folder = Join-Path $m 'inbox\Dropped Mod (v1)'
    Add-File (Join-Path $folder 'Scripts\main.lua') 'dropped-via-cmd'
    $src = Join-Path $m 'src'
    Add-File (Join-Path $src 'DragMod\Scripts\main.lua') 'drag-via-cmd'
    $dragZip = Join-Path $m 'Drop Me (v1).zip'
    New-Zip $src $dragZip 'DragMod'
    $cmdPath = Join-Path $here 'CashModLoader.cmd'
    $argLine = '""{0}" "{1}\" "{2}" < nul"' -f $cmdPath, $folder, $dragZip
    $env:CASHMODLOADER_GAME_ROOT = $m
    $env:CASHMODLOADER_INBOX = (Join-Path $m 'inbox')
    $env:CASHMODLOADER_STATE_DIR = (Join-Path $m 'state')
    $env:CASHMODLOADER_NOPAUSE = '1'
    try {
        $p = Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/c', $argLine -Wait -PassThru -WindowStyle Hidden
    } finally {
        Remove-Item Env:\CASHMODLOADER_GAME_ROOT, Env:\CASHMODLOADER_INBOX, Env:\CASHMODLOADER_STATE_DIR, Env:\CASHMODLOADER_NOPAUSE -ErrorAction SilentlyContinue
    }
    Check ($p.ExitCode -eq 0) 'T4f cmd wrapper: dropped folder with trailing backslash plus zip exits 0'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'Dropped Mod (v1)\Scripts\main.lua')) 'T4f folder dragged onto .cmd is installed'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'DragMod\Scripts\main.lua')) 'T4f zip dragged onto .cmd after the folder is installed'
    # Имя архива с & и скобками (частый случай "vendor & (v1).zip"): такой файл кладётся в Inbox,
    # потому что командная строка Windows ломает перетаскивание имён с & на .cmd.
    $specialZip = Join-Path $m 'inbox\Drop Me & (v2).zip'
    $src2 = Join-Path $m 'src2'
    Add-File (Join-Path $src2 'SpecialMod\Scripts\main.lua') 'special-via-cmd'
    New-Zip $src2 $specialZip 'SpecialMod'
    $env:CASHMODLOADER_GAME_ROOT = $m
    $env:CASHMODLOADER_INBOX = (Join-Path $m 'inbox')
    $env:CASHMODLOADER_STATE_DIR = (Join-Path $m 'state')
    $env:CASHMODLOADER_NOPAUSE = '1'
    try {
        $p2 = Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/c', ('""{0}" < nul"' -f $cmdPath) -Wait -PassThru -WindowStyle Hidden
    } finally {
        Remove-Item Env:\CASHMODLOADER_GAME_ROOT, Env:\CASHMODLOADER_INBOX, Env:\CASHMODLOADER_STATE_DIR, Env:\CASHMODLOADER_NOPAUSE -ErrorAction SilentlyContinue
    }
    Check ($p2.ExitCode -eq 0) 'T4f cmd wrapper: zip with & and parentheses in Inbox exits 0'
    Check (Test-Path -LiteralPath (Join-Path (Get-ModsDir $m) 'SpecialMod\Scripts\main.lua')) 'T4f zip with & and parentheses in Inbox installed via .cmd'

    # --- Task 4g: explicitly passed non-archive is an error, not silent success ---
    $m = New-Mock; [void]$mocks.Add($m)
    $lone = Join-Path $m 'inbox\lone.lua'
    Add-File $lone 'print(1)'
    $code = Invoke-Loader $m @($lone)
    Check ($code -eq 2) 'T4g explicitly passed lone .lua exits 2'
}
finally {
    foreach ($d in $mocks) {
        try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
}
Write-Host ""
Write-Host ("RESULT: {0} passed, {1} failed" -f $script:pass, $script:fail)
if ($script:fail -gt 0) { exit 1 } else { exit 0 }
