# Публичные интерфейсы и поставка

[Дерево функций](README.md#дерево-функций) · [Контракт CLI и MCP](product.md#5-cli-и-mcp) · [Паритет Swift](swift-parity.md)

## API CLI, MCP и Web

### API-01 Основная команда и диагностика

| Вызов | Результат и ошибки |
|---|---|
| `tenniarb [FILE.tenn \| LINK ...]` | Открывает окна и ссылки. Без аргументов восстанавливает черновики без имени или создаёт документ. Неизвестный флаг даёт код 2, ошибка запуска приложения даёт 1. |
| `tenniarb help`, `-h`, `-help`, `--help` | Печатает справку и завершает работу с 0. Для точных флагов используются определения соответствующей команды. |
| `tenniarb check [-json] [-fix] [-root DIR] [-entry FILE] FILE...` | Проверяет файлы без окна. `-json` возвращает массив диагностик, `-entry` задаёт контекст монтирования. По умолчанию читает. `-fix` пишет исправления для названий без кавычек и округляет `pos`. Коды 0 при отсутствии ошибок, 1 при ошибках документа, 2 при неправильном вызове или нечитаемом файле. |
| `tenniarb suggest [-json] [-root DIR] FILE...` | Только читает. Показывает повторяющиеся конструкции, стили и значения, лишние стили или переопределения. Код 0 с результатом, 2 при неправильном вызове или ошибке чтения. |

Код и проверки. [Маршрутизация](../../go/cmd/tenniarb/main.go#L54), [тест CLI](../../go/cmd/tenniarb/main_test.go), [Go `check`](../../go/check/check.go#L33), [тесты `check`](../../go/check/check_test.go), [проверка `-fix`](../../go/check/fixfile_test.go), [Go `suggest`](../../go/optimize/optimize.go#L80), [тесты оптимизатора](../../go/optimize/optimize_test.go), [окна](workspace.md#doc-документы-и-окна).

### API-02 Сборка файла, шаблоны и утилиты формата

| Вызов | Результат и ошибки |
|---|---|
| `tenniarb bundle [-root DIR] [-o OUT] FILE` | Раскрывает `--from-file`. Без `-o` пишет в stdout. Коды 0 при успехе, 1 при ошибке раскрытия или записи результата, 2 при неправильном вызове или недоступном входе. |
| `tenniarb gen [-root DIR] [-set name=value]... FILE ELEMENT` | Применяет шаблон одного элемента или экземпляра. Печатает текст. |
| `tenniarb generate [-root DIR] [-set name=value]... [-template TEXT\|@FILE] FILE ELEMENT` | Собирает вывод экземпляров под элементом. Применяет шаблон-обёртку из элемента, аргумента или файла. `gen` и `generate` возвращают 0 при успехе, 1 при ошибке дерева или шаблона, 2 при ошибке ввода. |
| `pen2tenn -o OUTDIR [-sidecars] [-check] file.pen ...` | Конвертирует Pen. `-sidecars` пишет карты и переменные. `-check` сопоставляет раскладку, `-check-all` расширяет набор, `-fonts DIR` задаёт шрифты измерения. [Команда](../../go/cmd/pen2tenn/main.go). |
| `canvas2tenn [-o OUT] FILE.canvas` и `tenn2canvas [-root DIR] [-o OUT] FILE.tenn` | Конвертируют JSON Canvas в Tenn и обратно. Без `-o` результат идёт в stdout. [Импорт](../../go/cmd/canvas2tenn/main.go), [экспорт](../../go/cmd/tenn2canvas/main.go). |
| `tenn-render [-root DIR] [-scale N] FILE [ELEMENT]` | Go-рендер пишет SVG в stdout. Пустой `ELEMENT` или `.` указывает корень документа. [Команда](../../go/cmd/tenn-render/main.go). |
| `tennlayout`, `tennranges`, `tenncomponents`, `tennref` | Служебные стенды. Первые три формируют дампы геометрии, диапазонов и компонентов. `tennref` принимает строки base64 и выдаёт JSON для сверки синтаксиса. [Вход `tennref`](../../go/cmd/tennref/main.go). |

Синтаксис и проверки. [Go `bundle`](../../go/cmd/tenniarb/bundle.go), [тесты `bundle`](../../go/cmd/tenniarb/bundle_test.go), [Go `gen`](../../go/cmd/tenniarb/gen.go), [тесты `gen`](../../go/cmd/tenniarb/gen_test.go), [Go `generate`](../../go/cmd/tenniarb/generate.go), [тесты `generate`](../../go/cmd/tenniarb/generate_test.go), [утилиты в `go/cmd`](../../go/cmd).

### API-03 Локальный MCP и жизненный цикл

- `tenniarb-mcp [-root DIR] [-dir SERVICE_DIR]` работает через stdio клиента MCP. Прокси передаёт сообщения локальному `tenniarb-service`. Сервис обслуживает несколько клиентов и приложений. Приложение подключает свой provider и публикует открытые документы, их версии, выбор и изменения.
- `-root` задаёт корень рабочих файлов. Без флага используется текущий каталог. Пути проверяются в границах root. `-dir` и `TENNIARB_SERVICE_DIR` задают расположение локального сервиса. Отключение приложения меняет доступность живых окон. Чтение и правки диска используют собственный файловый путь инструмента.
- `TENNIARB_MCP_LOG` задаёт журнал вызовов, `off` его отключает. Профилирование запрашивается настройкой `TENNIARB_PPROF`. Изменение настроек запущенного процесса действует при следующем запуске экземпляра.
- **Код и проверка.** [Go proxy](../../go/cmd/tenniarb-mcp/main.go), [Go service](../../go/mcpserver/service.go), [Go live registry](../../go/mcpserver/live.go), [Go provider](../../go/app/provider.go), [Go lifetime tests](../../go/mcpserver/service_test.go), [proxy E2E](../../go/cmd/tenniarb-mcp/main_test.go), [регистрация клиентов](../mcp.md#install), [границы MCP](../mcp.md#security).

### API-04 Инструменты MCP для чтения и проверки

| Инструмент | Вход и результат |
|---|---|
| `guide`, `read_skill` | Справочник синтаксиса по `topic` и встроенный скилл по `path`. Без `path` возвращается `SKILL.md`. |
| `get_state` | `file`, `path`, `depth`, `find` выбирают файл, ветку, глубину или совпадения. Результат включает тип отрисовки, открытие, признаки правок и диагностику. |
| `read` | `file` с `path` или `paths`. Печатает исходные строки, а для монтирования показывает содержимое файла-владельца. Источник точно соответствует строкам для `edit` с учётом версии чтения. |
| `validate`, `suggest` | `file` ограничивает проверку, без него обрабатывается пространство. `validate` возвращает предупреждения и ошибки, `suggest` сообщает варианты упрощения. |
| `layout` | `file`, `element`, `depth` возвращают размещение, переполнение и пересечения без изображения. |
| `render` | `element` или `elements` выбирают выходы, `scale` задаёт масштаб, `inspect` добавляет геометрию. `view` запрашивает снимок открытого окна и не комбинируется с `elements`. |
| `gen` | `file`, `element`, `set` возвращают сгенерированный текст. См. [генерацию](interchange.md#io-05-генерация-текста-из-компонентов). |

Код и проверки. [Схемы и реестр](../../go/mcpserver/server.go#L65), [тесты инструментов](../../go/mcpserver/tools_test.go), [проверка документов](../../go/mcpserver/check_test.go), [документация MCP](../mcp.md#tools).

### API-05 MCP-правки, выбор и присутствие

| Вход | Результат и граница |
|---|---|
| `edit {file, edits, render?, scale?}` | Применяет точные find/replace по порядку. Несовпадение, ошибка разбора или новая ошибка проверки отклоняют пакет. Для открытого файла обрабатывается живая версия. |
| `design {file, ops, render?, scale?}` | Адресует узлы путями. Операции вставки, замены, движения, удаления и смены свойства применяются единым изменением. `index` адресует повторяющиеся свойства. Неизвестный путь или новая ошибка не оставляют частичной правки в файле. |
| `refactor` | Переименование и перемещение сверяются с употреблениями `use`, `at` и `replace`. Перемещение отклоняется при несовместимом пути относительно экземпляра. Операции требуют актуальной версии затронутых файлов. |
| `selection`, `select` | Открытое приложение сообщает выбор и ссылки. Для `select` можно передать `file`, `nodes`, `reveal`, либо ссылку на место. `reveal` активирует окно и показывает первый узел. |
| `comments`, `reply`, `resolve`, `wait_comment` | Список, ответ, закрытие и ожидание событий для тредов. Хранение и маршрутизация описаны в [комментариях](interchange.md#io-08-комментарии-и-ответы-агента). |

Открытый в Go документ принимает правку через приложение как один undo-шаг и показывает её как несохранённую. Конфликт версии останавливает изменение. Агентские правки обслуживает отдельный цикл записи раз в десять секунд. Кнопка `Follow` переводит окно к месту работы агента, если пользователь не вводит текст. Правка внешним файловым редактором не создаёт MCP-присутствие.

Код и проверки. [Go `edit`](../../go/mcpserver/edit.go), [Go `design`](../../go/mcpserver/design.go), [Go `refactor`](../../go/mcpserver/refactor.go), [схемы](../../go/mcpserver/server.go#L65), [Go live tests](../../go/mcpserver/live_test.go), [Go `design_test`](../../go/mcpserver/design_test.go), [Go Follow](../../go/app/agent.go), [Go таймер](../../go/app/shell.go#L126).

### API-06 Web-пакеты и данные хоста

| Пакет | Точка входа и результат |
|---|---|
| `@tenniarb/core` | `parse`, `readTenn`, модель, сериализация, классические операции, вычисления и undo. `readTenn` возвращает `null` при ошибке синтаксиса. [Экспорты](../../web/packages/core/src/index.ts). |
| `@tenniarb/markdown` | Лексер, разметка и HTML-преобразования Markdown. [Экспорты](../../web/packages/markdown/src/index.ts). |
| `@tenniarb/render` | Размещение, рисование и SVG, отдельный Node entry. `tenniarb-render INPUT -o OUTPUT` пишет PDF, PNG или SVG по расширению и принимает `--element` и `--scale`. Файлы монтирования передаёт хост. [Экспорты](../../web/packages/render/src/index.ts), [CLI](../../web/packages/render/src/cli.ts), [манифест](../../web/packages/render/package.json). |
| `@tenniarb/editor` | `mount(el, options)` создаёт сеанс редактора. Настройки `outline`, `properties`, `toolbar`, `readonly`, `element` задают поверхность. `onChange`, `saveFile`, `pickImage`, `onHelp` связывают действия с хостом. `EditorHandle` даёт zoom, поиск, изменения, печать, undo/redo и `destroy`. [Экспорты](../../web/packages/editor/src/index.ts), [контракт mount](../../web/packages/editor/src/mount.ts#L27). |
| `@tenniarb/embed` | `render` и `run` встраивают Tenn, `createTree`, `elementTree` и `pathOf` дают навигацию. Бандл используется для интерактивного HTML. [Экспорты](../../web/packages/embed/src/index.ts). |
| `@tenniarb/viewer` | Страница чтения принимает `?file=`, локальный выбор или drag-and-drop. Внешней перезаписи файла нет. [Вход](../../web/packages/viewer/src/main.ts). |
| `@tenniarb/mindmap` | `create`, `render`, `mindmapNodeView` используют текст одного элемента без вычислительного движка. Сохранение и синхронизацию обеспечивает хозяин редактора. [Экспорты](../../web/packages/mindmap/src/index.ts). |

Проверки. [Go/Web паритет геометрии](../../web/packages/render/test/scene-parity.test.ts), [Web редактор](../../web/packages/editor/test), [Web mindmap](../../web/packages/mindmap/test), [контракт размещения](engine.md#eng-формат-и-движок).

## DIST Настройки, сборка и поставка

### DIST-01 Настройки, справка и обновления

- **Go.** Системный пункт настроек или `Edit > Preferences...` (`Cmd+,`) открывает тему, глубину раскрытия Outline, цвет холста, экспорт, быстрые стили, проверку обновлений и открытие файлов агента. Настройки стеклянных панелей и `Glass panels over the scene` больше нет; поле `panesGlass` в существующем `settings.json` игнорируется без миграции и не влияет на единый стиль карточек из [NAV-04a](workspace.md#nav-04a-карточки-рабочей-области-в-стиле-rex). `Prefs.Save` пишет `settings.json`, открытые окна применяют затронутые настройки. `Help > Tenniarb Help` (`Cmd+Shift+/`) открывает встроенную справку. `Check for Updates...` показывает результат и может открыть страницу загрузки. `About Tenniarb` показывает версию.
- **Swift.** `Tenniarb > Settings…` (`Cmd+,`) открывает `PreferencesController`, `Help` открывает окно справки. Ключи приложения принадлежат Swift и требуют своей проверки при изменении темы, Outline или экспорта.
- **Web.** `EditorOptions.settings` задаёт стартовые предпочтения, `EditorHandle.setSettings` обновляет живые параметры. Первоначальное раскрытие Outline применяется при mount. Хост владеет способом сохранения настроек.
- **Код и проверка.** [Go меню](../../go/app/menus.go#L136), [Go настройки](../../go/app/prefs.go), [Go хранилище](../../go/app/config.go), [Go обновление](../../go/app/update.go), [Go проверки настроек](../../go/app/config_test.go), [Swift настройки](../../Tenniarb/views/PreferencesController.swift), [Web настройки](../../web/packages/editor/src/settings.ts).

### DIST-02 Локальная сборка и установка

- Цель Xcode по умолчанию использует нативную архитектуру `uname -m`, чтобы `make swift-run` и другие Swift-команды не выбирали неоднозначный destination. Проверка: `make -n swift-run` показывает `platform=macOS,arch=<uname -m>`.

- `make app` собирает Go `.app`, `make go-mcp` собирает прокси и сервис, `make go-cli-install` и `make go-mcp-install` устанавливают бинарники в `GOBIN`. `make build` собирает Swift Debug через Xcode. `make web` собирает npm workspaces, `make embed` собирает бандл для браузера и интерактивного экспорта. Production использует `github.com/haiodo/gowt v0.16.6` из module cache; `replace github.com/haiodo/gowt => ../../gowt` удалён. Релиз обязан содержать используемые API `SetTitleVisible`, `SetInspectorContentFullHeight`, `SetInspectorEdgeLineVisible`, `ToolbarItemWidth`, исправления title visibility, full-height metrics, flat sidebar scroll material/backdrop и inspector edge line из [NAV-04a](workspace.md#nav-04a-карточки-рабочей-области-в-стиле-rex).
- `tenniarb install [-dir DIR] [-mcp] [-codex|-claude|-opencode|-agents] [-log PATH] [-pprof ADDR] [-bin PATH]` ставит скилл и при запросе регистрирует MCP. `-dir` делает установку скилла в явную папку и несовместим с `-mcp`. Отдельные команды доступны в Go `Help > Install Agent Skill` и `Install MCP for Agents`.
- `make install` устанавливает Go приложение на macOS, CLI, прокси, сервис, скилл и настройки MCP, завершает запущенные процессы. Черновики восстанавливаются через [жизненный цикл документа](workspace.md#doc-05-закрытие-выход-и-восстановление-после-сигнала). `make agent-install` ставит конфигурацию, `make skill-install` ставит скилл. Ошибку установки следует отличать от ошибки запуска уже зарегистрированного прокси.
- **Код и проверка.** [Makefile](../../Makefile), [CLI `install`](../../go/cmd/tenniarb/install.go), [тест `install`](../../go/cmd/tenniarb/install_test.go), [регистрация MCP](../../go/mcpinstall/mcpinstall.go), [упаковка](../../go/packaging).

### DIST-03 Проверки, пакеты и релиз

| Точка входа | Условия и результат |
|---|---|
| `make go-test`, `make examples-check` | Go vet и тесты, отдельная проверка файлов примера. Локальные оконные Go-тесты запускаются с разрешения владельца. |
| `make run ARGS="..."` | Запускает Go-приложение из рабочего дерева и передаёт аргументы приложению. |
| `make web-test`, `make web` | TypeScript typecheck и тесты, отдельная сборка пакетов. JavaScript использует инструменты из проекта. |
| `make build`, `make lint`, `make test`, `make test-only T=...`, `make perf` | Swift локально. `make test` и тесты, открывающие окна, требуют разрешения владельца. Отдельная схема задаёт perf. |
| CI | Go vet и тесты на macOS, Linux, Windows. Web typecheck/test/build на Node 24. Linux GUI под Xvfb. Проверка пакетов трёх ОС. |
| Повтор CI | После `failure` или `cancelled` первая попытка повторяется один раз, только если все завершившиеся ошибкой или отменённые задания не имеют шагов и отмечены GitHub как не получившие раннер. Пропущенные зависимые задания не препятствуют повтору. Реальные падения и отмены без такой отметки не повторяются. Workflow не делает checkout. |
| Снимки CI | Независимая задача запускает приложение с корневым `tenniarb.tenn` на macOS, Linux и Windows и сохраняет реальный снимок окна с картой возможностей как артефакт для каждой ОС. Снимок содержит целое окно без рабочего стола и панели задач. Отсутствие PNG завершает задачу ошибкой. Linux использует GTK и Xvfb. |
| `make go-pkg-mac`, `make go-pkg-win`, `make go-pkg-linux`, тег или ручной запуск release workflow | Сборка Go-пакетов с версией из тега в release workflow. Создаётся черновик, если релиза нет, затем загружаются артефакты. Публикация и Git push выполняются владельцем. |

Перед релизом `GO_SHORT` и раздел `## Version <версия>` в changelog совпадают с версией тега, а `## Unreleased` остаётся пустым. Записи версии описывают изменения после последнего опубликованного релиза. Workflow извлекает текст от заголовка версии до следующего заголовка `## Version`; в описании указаны неподписанные пакеты и их платформы. Проверка: сравнить тег, `GO_SHORT`, заголовок и результат извлечения с помощью команды workflow.

Предрелизная проверка `TestMoveLinkPreviewsNewControlPoint` в `go/scene/linkmove_test.go` проверяет контрольную точку связи как середину центров двух рамок разной ширины плюс смещение, независимо от метрик шрифта.

Пакеты Windows и Linux содержат полный каталог `libraries` с лицензиями рядом с исполняемым файлом; macOS содержит его в `Contents/Resources`. Установка Linux копирует каталог рядом с установленным приложением, не удаляет пользовательские файлы и при повторной установке не создаёт вложенный каталог `libraries/libraries`. Проверка: распаковать пакеты, сравнить каталоги с исходным и дважды установить Linux-пакет в отдельный каталог с пользовательским файлом.

Код и проверки. [Makefile](../../Makefile), [CI](../../.github/workflows/ci.yml), [release workflow](../../.github/workflows/release.yml), [Changelog](../Changelog.md), [правило репозитория](../../AGENTS.md).
