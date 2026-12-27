# CashModLoader — автоматическая установка модов Cash Cleaner Simulator.
# Запуск: CashModLoader.cmd (или этот файл из Windows PowerShell). Подробности — README.md.
[CmdletBinding()]
param(
    [string]$GameRoot = '',
    [string]$Inbox = '',
    [string]$StateDir = '',
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$Items = @()
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:LoaderDir = Split-Path -Parent $MyInvocation.MyCommand.Path
# Переменные окружения нужны автотестам, чтобы запускать настоящий .cmd на временном макете игры.
if (-not $GameRoot -and $env:CASHMODLOADER_GAME_ROOT) { $GameRoot = $env:CASHMODLOADER_GAME_ROOT }
if (-not $Inbox -and $env:CASHMODLOADER_INBOX) { $Inbox = $env:CASHMODLOADER_INBOX }
if (-not $StateDir -and $env:CASHMODLOADER_STATE_DIR) { $StateDir = $env:CASHMODLOADER_STATE_DIR }
if (-not $GameRoot) { $GameRoot = Split-Path -Parent $script:LoaderDir }
if (-not $Inbox) { $Inbox = Join-Path $script:LoaderDir 'Inbox' }
if (-not $StateDir) { $StateDir = $script:LoaderDir }
if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
$script:LogFile = Join-Path $StateDir 'loader.log'
$script:BackupRoot = Join-Path $StateDir ('_backups\' + (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
$script:BackupUsed = $false
$script:HadErrors = $false
$prefix = 'Cash Cleaner Simulator/CashCleanerSimulator/'
# Моды, входящие в поставку UE4SS: их файлы пользовательские архивы не перезаписывают.
$builtinNames = @('BPModLoaderMod', 'BPML_GenericFunctions', 'shared', 'Keybinds', 'CheatManagerEnablerMod', 'ConsoleCommandsMod', 'ConsoleEnablerMod', 'LineTraceMod', 'SplitScreenMod')

function Write-Line {
    param([string]$Text = '', [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
    try { Add-Content -LiteralPath $script:LogFile -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch { }
}

function Expand-ModArchive {
    param([string]$Archive, [string]$Destination)
    $ErrorActionPreference = 'Continue'
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $ext = [IO.Path]::GetExtension($Archive).ToLowerInvariant()
    if ($ext -eq '.rar') {
        foreach ($tool in @('C:\Program Files\WinRAR\UnRAR.exe', 'C:\Program Files\WinRAR\WinRAR.exe')) {
            if (-not (Test-Path -LiteralPath $tool)) { continue }
            if ($tool -like '*UnRAR.exe') { & $tool 'x' '-y' '-inul' $Archive ($Destination.TrimEnd('\') + '\') 2>&1 | Out-Null }
            else { & $tool 'x' '-ibck' '-y' $Archive ($Destination.TrimEnd('\') + '\') 2>&1 | Out-Null }
            if ($LASTEXITCODE -eq 0) { return $true }
        }
        return $false
    }
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (Test-Path -LiteralPath $tar) {
        & $tar '-xf' $Archive '-C' $Destination 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { return $true }
    }
    if ($ext -eq '.zip') {
        try { Expand-Archive -LiteralPath $Archive -DestinationPath $Destination -Force; return $true } catch { return $false }
    }
    return $false
}

function Get-InstallPlan {
    param([string]$Root, [string]$SourceName)

    $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')
    $files = @(Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force)
    $rels = @{}
    foreach ($f in $files) { $rels[$f.FullName] = $f.FullName.Substring($rootFull.Length + 1).Replace('\', '/') }
    $plan = New-Object System.Collections.ArrayList
    $claimed = @{}
    $pakExt = @('.pak', '.utoc', '.ucas', '.sig')

    # 1. Архив повторяет структуру игры — файлы из известных каталогов идут по точным путям.
    foreach ($f in $files) {
        $r = $rels[$f.FullName]
        $rel = $null; $kind = $null; $enable = ''
        if ($r -match '(?:^|/)CashCleanerSimulator/Content/Paks/(~mods|LogicMods)/(.+)$') {
            $rel = $prefix + 'Content/Paks/' + $Matches[1] + '/' + $Matches[2]; $kind = 'Pak'
        } elseif ($r -match '(?:^|/)Content/Paks/(~mods|LogicMods)/(.+)$') {
            $rel = $prefix + 'Content/Paks/' + $Matches[1] + '/' + $Matches[2]; $kind = 'Pak'
        } else {
            $modName = $null; $inner = $null
            if ($r -match '(?:^|/)CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/([^/]+)/(.+)$') { $modName = $Matches[1]; $inner = $Matches[2] }
            elseif ($r -match '(?:^|/)Binaries/Win64/ue4ss/Mods/([^/]+)/(.+)$') { $modName = $Matches[1]; $inner = $Matches[2] }
            elseif ($r -match '(?:^|/)ue4ss/Mods/([^/]+)/(.+)$') { $modName = $Matches[1]; $inner = $Matches[2] }
            if ($modName) {
                if ($builtinNames -contains $modName) { $claimed[$f.FullName] = $true; continue }
                $enable = $prefix + 'Binaries/Win64/ue4ss/Mods/' + $modName
                $rel = $enable + '/' + $inner; $kind = 'Mod'
            }
        }
        if ($kind) {
            $claimed[$f.FullName] = $true
            [void]$plan.Add(@{ Src = $f.FullName; Rel = $rel; Kind = $kind; EnableDir = $enable })
        }
    }

    # 2. Для остальных файлов — эвристика: папки Lua/C++-модов (Scripts/main.lua или mod.json).
    $modDirs = New-Object System.Collections.ArrayList
    foreach ($f in $files) {
        if ($claimed.ContainsKey($f.FullName)) { continue }
        $r = $rels[$f.FullName]
        $d = $null
        if ($r -match '^(.*)/Scripts/main\.lua$') { $d = $Matches[1] }
        elseif ($r -match '^Scripts/main\.lua$') { $d = '' }
        elseif ($r -match '^(.*)/mod\.json$') { $d = $Matches[1] }
        elseif ($r -match '^mod\.json$') { $d = '' }
        if ($null -ne $d -and -not $modDirs.Contains($d)) { [void]$modDirs.Add($d) }
    }
    foreach ($d in $modDirs) {
        if ($d -eq '') { $name = $SourceName }
        else { $name = $d.Substring($d.LastIndexOf('/') + 1) }
        $safe = ($name -replace '[\\/:*?"<>|]', '_').Trim()
        if (-not $safe) { $safe = 'Mod_' + [guid]::NewGuid().ToString('N').Substring(0, 8) }
        if ($builtinNames -contains $safe) { continue }
        $base = if ($d -eq '') { '' } else { $d + '/' }
        $enable = $prefix + 'Binaries/Win64/ue4ss/Mods/' + $safe
        foreach ($f in $files) {
            if ($claimed.ContainsKey($f.FullName)) { continue }
            $r = $rels[$f.FullName]
            if ($base -and -not $r.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $inside = if ($base) { $r.Substring($base.Length) } else { $r }
            if (-not $inside) { continue }
            if ($pakExt -contains $f.Extension.ToLowerInvariant()) { continue }
            $claimed[$f.FullName] = $true
            [void]$plan.Add(@{ Src = $f.FullName; Rel = ($enable + '/' + $inside); Kind = 'Mod'; EnableDir = $enable })
        }
    }

    # 3. Оставшиеся pak-файлы — группой по базовому имени.
    $seen = @{}
    foreach ($f in $files) {
        if ($claimed.ContainsKey($f.FullName)) { continue }
        $ext = $f.Extension.ToLowerInvariant()
        if ($ext -ne '.pak' -and $ext -ne '.utoc') { continue }
        $r = $rels[$f.FullName]
        $idx = $r.LastIndexOf('/')
        $dirRel = if ($idx -ge 0) { $r.Substring(0, $idx) } else { '' }
        if ($dirRel -match '(?:^|/)Content/Paks(?:/|$)') { continue }
        $baseName = [IO.Path]::GetFileNameWithoutExtension($r)
        $key = ($dirRel + '|' + $baseName).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $destFolder = '~mods'
        if (($dirRel + '/' + $baseName).ToLowerInvariant().Contains('logicmods')) { $destFolder = 'LogicMods' }
        foreach ($g in $files) {
            if ($claimed.ContainsKey($g.FullName)) { continue }
            $gr = $rels[$g.FullName]
            $gidx = $gr.LastIndexOf('/')
            $gdir = if ($gidx -ge 0) { $gr.Substring(0, $gidx) } else { '' }
            if ($gdir -ne $dirRel) { continue }
            $gbase = [IO.Path]::GetFileNameWithoutExtension($gr)
            $gext = $g.Extension.ToLowerInvariant()
            if (($gbase -ieq $baseName) -and ($pakExt -contains $gext)) {
                $claimed[$g.FullName] = $true
                $leaf = if ($gidx -ge 0) { $gr.Substring($gidx + 1) } else { $gr }
                [void]$plan.Add(@{ Src = $g.FullName; Rel = ($prefix + 'Content/Paks/' + $destFolder + '/' + $leaf); Kind = 'Pak'; EnableDir = '' })
            }
        }
    }

    if ($plan.Count -eq 0) { return }
    return @($plan | Sort-Object -Property { $_.Rel })
}

function Install-Plan {
    param($Plan)

    $installed = 0; $updated = 0; $kept = 0
    $enableDirs = New-Object System.Collections.ArrayList
    foreach ($p in $Plan) {
        $dest = Join-Path $GameRoot ($p.Rel.Replace('/', '\'))
        $destDir = Split-Path -Parent $dest
        if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
        if ($p.Kind -eq 'Mod' -and $p.EnableDir -and -not $enableDirs.Contains($p.EnableDir)) { [void]$enableDirs.Add($p.EnableDir) }

        if (Test-Path -LiteralPath $dest -PathType Leaf) {
            $same = $false
            if ((Get-Item -LiteralPath $dest).Length -eq (Get-Item -LiteralPath $p.Src).Length) {
                $same = ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $p.Src -Algorithm SHA256).Hash)
            }
            if ($same) { continue }
            # Пользовательские настройки мода при обновлении не затираем: новый вариант кладём рядом как .new.
            if ($p.Kind -eq 'Mod' -and ((Split-Path -Leaf $dest) -match '^(config\.lua|.*\.(ini|cfg|conf|toml))$')) {
                Copy-Item -LiteralPath $p.Src -Destination ($dest + '.new') -Force
                $kept++
                Write-Line ("  конфиг сохранён: " + $p.Rel + "  (новый вариант по умолчанию: " + (Split-Path -Leaf $dest) + ".new)") Yellow
                continue
            }
            $bak = Join-Path $script:BackupRoot ($p.Rel.Replace('/', '\'))
            $bakDir = Split-Path -Parent $bak
            if (-not (Test-Path -LiteralPath $bakDir)) { New-Item -ItemType Directory -Path $bakDir -Force | Out-Null }
            if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $dest -Destination $bak -Force }
            $script:BackupUsed = $true
            Copy-Item -LiteralPath $p.Src -Destination $dest -Force
            $updated++
            Write-Line ("  обновлён: " + $p.Rel + "  (старая версия сохранена в _backups)") Yellow
        } else {
            Copy-Item -LiteralPath $p.Src -Destination $dest -Force
            $installed++
            Write-Line ("  установлен: " + $p.Rel) Green
        }
    }
    foreach ($ed in $enableDirs) {
        $dir = Join-Path $GameRoot ($ed.Replace('/', '\'))
        $en = Join-Path $dir 'enabled.txt'
        if (-not (Test-Path -LiteralPath $en)) {
            [IO.File]::WriteAllText($en, '')
            Write-Line ("  включён мод (создан enabled.txt): " + $ed) Green
        }
    }
    Write-Line ("  Файлов: установлено $installed, обновлено $updated, конфигов сохранено $kept, без изменений остальные")
}

# ------------------------------- main -------------------------------
Write-Line ''
Write-Line '=== CashModLoader ===' Cyan
$gameDir = Join-Path $GameRoot 'Cash Cleaner Simulator\CashCleanerSimulator'
$exe = Join-Path $gameDir 'Binaries\Win64\CashCleanerSim-Win64-Shipping.exe'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
    Write-Line ("ОШИБКА: игра не найдена. Ожидался файл: " + $exe) Red
    exit 1
}

# При перетаскивании на .cmd путь к папке приходит с хвостовым "\", который ломает разбор аргументов powershell -File.
# Поэтому .cmd кладёт исходную строку в CASHMODLOADER_DROP, а разбираем её здесь сами.
if (-not $Items -or $Items.Count -eq 0) {
    $rawDrop = $env:CASHMODLOADER_DROP
    if ($rawDrop) {
        foreach ($m in [regex]::Matches($rawDrop, '"([^"]+)"|(\S+)')) {
            if ($m.Groups[1].Success) { $Items += $m.Groups[1].Value } else { $Items += $m.Groups[2].Value }
        }
    }
}

if (-not $Items -or $Items.Count -eq 0) {
    if (-not (Test-Path -LiteralPath $Inbox)) { New-Item -ItemType Directory -Path $Inbox -Force | Out-Null }
    $junk = @('desktop.ini', 'thumbs.db')
    $found = @(Get-ChildItem -LiteralPath $Inbox -Force | Where-Object { $_.PSIsContainer -or ((@('.txt', '.md') -notcontains $_.Extension.ToLowerInvariant()) -and ($junk -notcontains $_.Name.ToLowerInvariant())) })
    if ($found.Count -eq 0) {
        Write-Line ("Папка Inbox пуста: " + $Inbox) Yellow
        Write-Line 'Положите туда скачанные архивы модов (.zip, .7z, .rar) или распакованные папки и запустите CashModLoader.exe ещё раз.' Yellow
        Write-Line 'Можно также перетащить архивы или папки мышкой прямо на CashModLoader.exe.'
        Write-Line ''
        exit 0
    }
    $Items = @($found | ForEach-Object { $_.FullName })
}

$processed = 0; $failed = 0
foreach ($raw in $Items) {
    if (-not $raw) { continue }
    $extractDir = Join-Path ([IO.Path]::GetTempPath()) ('CashModLoader_' + [guid]::NewGuid().ToString('N'))
    try {
        $itemPath = $raw.Trim().Trim('"')
        if ($itemPath -notmatch '^[A-Za-z]:[\\/]*$') { $itemPath = $itemPath.TrimEnd('\', '/') }
        if (-not $itemPath) { throw 'пустой путь' }
        if (-not [IO.Path]::IsPathRooted($itemPath)) { $itemPath = Join-Path (Get-Location).Path $itemPath }
        $name = Split-Path -Leaf $itemPath
        Write-Line ''
        Write-Line ("== " + $name) Cyan
        if (-not (Test-Path -LiteralPath $itemPath)) { throw ("не найдено: " + $itemPath) }
        if (Test-Path -LiteralPath $itemPath -PathType Container) {
            Copy-Item -LiteralPath $itemPath -Destination $extractDir -Recurse -Force
            $sourceName = [IO.Path]::GetFileName($itemPath.TrimEnd('\', '/'))
        } else {
            $ext = [IO.Path]::GetExtension($name).ToLowerInvariant()
            if (@('.zip', '.7z', '.rar', '.tar', '.gz', '.tgz') -notcontains $ext) { throw ("это не архив и не папка (" + $name + ")") }
            if (-not (Expand-ModArchive -Archive $itemPath -Destination $extractDir)) { throw ("не удалось распаковать " + $name) }
            $sourceName = [IO.Path]::GetFileNameWithoutExtension($name)
        }
        $plan = @(Get-InstallPlan -Root $extractDir -SourceName $sourceName)
        if ($plan.Count -eq 0) {
            Write-Line '  Не удалось распознать мод: внутри нет Lua/C++-мода (Scripts/main.lua или mod.json), pak-файлов или структуры CashCleanerSimulator. Файлы игры и загрузчика не изменялись.' Yellow
            $script:HadErrors = $true; $failed++; continue
        }
        Install-Plan -Plan $plan
        $processed++
    } catch {
        Write-Line ("  ОШИБКА: " + $_.Exception.Message) Red
        $script:HadErrors = $true; $failed++
    } finally {
        if (Test-Path -LiteralPath $extractDir) { Remove-Item -LiteralPath $extractDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Write-Line ''
if ($script:BackupUsed) { Write-Line ("Старые версии заменённых файлов: " + $script:BackupRoot) Yellow }
Write-Line ("Готово. Источников установлено/обновлено: $processed, с ошибками: $failed. Лог: " + $script:LogFile) $(if ($script:HadErrors) { 'Yellow' } else { 'Green' })
if ($script:HadErrors) { exit 2 }
exit 0
