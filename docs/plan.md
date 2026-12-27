# CashModLoader — план реализации

**Цель:** автоматическая установка модов Cash Cleaner Simulator из Inbox/перетаскиванием.
**Архитектура:** один PowerShell-скрипт `CashModLoader.ps1` (распознавание → план → установка с бэкапом) + `CashModLoader.cmd` для двойного клика. Документация в `docs/design.md`.
**Проверка:** `Test-CashModLoader.ps1` гоняет скрипт отдельным процессом Windows PowerShell на временном макете игры (архивы собираются `tar.exe`).

## Задачи

### Task 1: Каркас + распознавание Lua-мода из zip
- [x] RED: тест `MyCounter-1.2.zip` (`MyCounter/Scripts/main.lua`, helper, README) → в макете нет `...\ue4ss\Mods\MyCounter\Scripts\main.lua`; тест падает.
- [x] GREEN: `CashModLoader.ps1` — параметры `-GameRoot -Inbox -StateDir`, проверка exe игры, распаковка `tar.exe`, эвристика `Scripts/main.lua`, копирование, пустой `enabled.txt`, код 0.
- [x] Повторный запуск с тем же zip: файлы не перезаписываются, `_backups` не создаётся.

### Task 2: Pak-файлы и LogicMods
- [x] RED: zip с trio `DemoMod_P.pak/.ucas/.utoc` + readme → ожидаем файлы в `Content\Paks\~mods`, readme не копируется; zip с `LogicMods/Foo_P.pak` → в `LogicMods`.
- [x] GREEN: группировка `.pak/.utoc/.ucas/.sig` по базовому имени, выбор папки по `LogicMods` в пути/имени.

### Task 3: Структура игры, папки-источники, обновления
- [x] RED: архив с `CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/DemoLua/Scripts/main.lua` и `CashCleanerSimulator/Content/Paks/~mods|LogicMods/...` → точные пути; папка в Inbox вместо архива; обновление меняет `main.lua`, сохраняет посторонний `denomination-selections.tsv`, кладёт старую версию в `_backups`.
- [x] GREEN: якорные regex-правила, копирование папки во временный каталог, SHA-256 сравнение, бэкап, дозапись `EnableDir`.
- [x] После ревью: смешанный архив (структура + плоский Lua-мод) ставит обе части; базовый pak игры не копируется; существующие `config.lua`/`*.ini` при обновлении сохраняются, новый вариант — `.new`.

### Task 4: Безопасность загрузчика и UX
- [x] RED: архив с `CashCleanerSimulator/Binaries/Win64/ue4ss/UE4SS.dll` и `dwmapi.dll` → исходные файлы не изменены, код 2; пустой Inbox → код 0.
- [x] GREEN: якоря не покрывают файлы загрузчика/игру и встроенные моды UE4SS; непознанные источники → ошибка 2; подсказка при пустом Inbox.
- [x] `CashModLoader.cmd` (chcp 65001, `-ExecutionPolicy Bypass`, пауза, возврат кода, `CASHMODLOADER_DROP` для перетаскивания), `README.md`, `Inbox\readme.txt`.
- [x] После ревью: перетаскивание папки с хвостовым `\` на `.cmd` работает; `&` в имени — через Inbox.

### Task 5: Проверка и ревью
- [x] Прогнать `Test-CashModLoader.ps1` в Windows PowerShell 5.1: 82 passed, 0 failed.
- [x] Дополнительно: `.7z` и `.rar` распакованы через загрузчик; архив, собранный из реальных файлов Tier3CounterExpansion, установлен в макет игры байт-в-байт (9 Lua-файлов + 3 pak).
- [x] Запустить загрузчик на реальной игре с пустым Inbox: ничего не меняется, код 0.
- [x] Запросить ревью субагентом, исправить Critical/Important, повторить тесты.
