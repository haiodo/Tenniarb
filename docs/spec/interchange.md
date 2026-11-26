# Обмен данными и совместная работа

[Дерево функций](README.md#дерево-функций) · [Контракт экспорта](product.md#4-представления-и-экспорт) · [Паритет Swift](swift-parity.md)

## IO Обмен, ссылки и совместная работа

### IO-01 Экспорт элемента

| Точка входа | Условие и результат |
|---|---|
| Go `File > Export > Export as PNG...` | Выбран вложенный в документ элемент. Строит текущее содержимое холста и пишет растровый PNG. Настройка нативного разрешения меняет масштаб, настройка фона меняет прозрачность. |
| Go `File > Export > Export as SVG...` | Те же исходные данные. Вывод в векторный SVG с CSS-анимациями, если сцена их задаёт. |
| Go `File > Export > Export as HTML...` | HTML содержит изображение PNG. Для просмотра достаточно браузера. |
| Go `File > Export > Export as interactive HTML...` | HTML содержит браузерный бандл и `.tenn` с раскрытыми монтированиями. Отсутствующий бандл приводит к ошибке экспорта. |
| Swift кнопка экспорта с иконкой Share | `Export as HTML`, `Export as interactive HTML`, `Export as PNG`, `Export as JSON`, `Export as PDF`, `Export current to file` используют текущий выбранный элемент. Задействованный формат зависит от обработчика и вида документа. |
| Swift `File > Export SVG…` | Экспорт сцены в SVG с теми же CSS-анимациями, что Go. |
| Web кнопка Share | Действия браузерного редактора создают выходной `Blob` или открывают печать. Хост получает файл через `saveFile`, иначе браузер скачивает его. Интерактивный HTML требует `embedBundleUrl`. |

SVG содержит для каждого анимированного узла привязку к CSS-анимации с длительностью, easing и числом повторов. Для каждого имени записывается один блок `@keyframes` с исходными смещениями и значениями кадров. Без выполнения CSS изображение показывает первый кадр. Сцена без анимаций не содержит CSS анимаций. Проверка использует общую фикстуру `animations` и статичную сцену.

Исходный документ и undo не меняются. Диалог без выбранного файла прекращает операцию. В Go без выбранного элемента появляется `Select an element to export`. При изменениях формата проверяй размеры, текст, изображения, связи и особенности формата.

Код и проверки. [Go `exportMenu`, `exportTo`](../../go/app/exports.go#L18), [Go `exportScene`](../../go/app/export_scene.go), [Go экспорт](../../go/app/export_test.go), [Go сцены](../../go/app/export_scene_test.go), [Swift Share](../../Tenniarb/controllers/EditorViewController.swift#L291), [Swift `ExportManager`](../../Tenniarb/views/ExportManager.swift#L60), [Swift `SceneExport`](../../Tenniarb/views/SceneExport.swift), [Swift тесты](../../TenniarbTests/SceneExportTests.swift), [Web экспорт](../../web/packages/editor/src/export.ts).

### IO-02 PNG выделения, снимок и страницы

- **Go.** `File > Export > Selection as PNG...` (`Cmd+Shift+E`) и `Selection as PNG at Scale > 1x... / 2x... / 3x...` сохраняют изображение. `Edit > Copy as PNG` (`Cmd+Shift+C`) кладёт его в буфер. В сцене пустой выбор означает весь экран, у классической диаграммы путь выделения требует выбора. Границы берутся из выбранных узлов или экрана.
- **Go.** `Element > Export Pages > PNG... / PDF...` обходит элементы, пишет отдельные PNG или один многостраничный PDF. Прогресс виден в окне. Ошибки отдельных страниц выводятся в отчёте о пропуске.
- **Состав страниц.** PNG и PDF обходят текущий элемент и его потомков в порядке дерева, включая корень документа при его выборе. Номер PNG соответствует позиции в этом списке, даже если другая страница пропущена; ширина номера не меньше двух цифр.
- **Отчёт.** Ни одной записанной страницы - бокс `No pages written to <dest>`; часть записана - строка `N of M pages written to <dest>, skipped: a, b` (в сцене на холсте, в классическом окне модальным боксом); все записаны - отчёта нет; ошибка записи файла - бокс `Export failed` с текстом ошибки. Файл без единой страницы не создаётся. Инвариант проверяет `PagesReport` в `TenniarbTests/SceneExportTests`.
- **Swift.** `File > Selection as PNG…`, `Selection as PNG at Scale`, `Export Pages as PNG…`, `Export Pages as PDF…` используют `SceneExport`. `File > Page Setup… / Print…` ведёт в AppKit. Размеры, прозрачность и полнота набора элементов требуют отдельных проверок.
- **Код и проверка.** [Go PNG](../../go/app/export_png.go#L130), [Go страницы](../../go/app/export_pages.go), [тест PNG](../../go/app/export_png_test.go), [тест страниц](../../go/app/export_pages_test.go), [Swift File menu](../../Tenniarb/Application.swift#L187), [Swift обработчики](../../Tenniarb/views/SceneExport.swift), [Swift `SceneExportTests`](../../TenniarbTests/SceneExportTests.swift).

### IO-03 Представления в буфере обмена

- **Go.** `Edit > Cut / Copy / Paste` (`Cmd+X/C/V`) сначала обслуживает активный текстовый редактор. На холсте копирование сериализует `.tenn`. Вставка распознаёт команды, затем пробует создать item из обычного текста. `Paste as Item` и `Paste as Item Set` вызывают эти режимы явно. Мутации буфера и мутации документа независимы. Вставка в документ идёт через его операции.
- **Swift.** Стандартные Cut/Copy/Paste используют AppKit. `ClipboardUtils` принимает изображение файла, PNG/TIFF или Tenn-текст. Share предлагает `Copy as HTML`, `Copy as PNG`, `Copy as JSON`. HTML может передавать одновременно разметку и обычный текст.
- **Код и проверка.** [Go `cmdCopy`, `cmdPaste`](../../go/app/commands.go#L56), [Go сценарии](../../go/app/parity_gui_test.go), [Swift `ClipboardUtils`](../../Tenniarb/Utils/ClipboardUtils.swift), [Swift Share](../../Tenniarb/views/ExportManager.swift#L60), [редактирование](editing.md).

### IO-04 Импорт Pen и работа с JSON Canvas

- **Pen.** `File > Import Pen File...` в Go принимает один или несколько `.pen`. Конвертер читает JSON, преобразует узлы, свойства и компоненты, пишет `.tenn` рядом с первым входным файлом и открывает результат. Неподдерживаемое содержимое попадает в заметки. Swift использует `File > Import Pen File…` и отдельный движок `PenImport`. Сравнение геометрии конвертера покрывает выбранные входы.
- **JSON Canvas.** `File > Open...` принимает `.canvas`, проверяет IDs, типы и концы связей, преобразует в редактируемое представление Tenn. `Save As...` с `.canvas` сериализует назад. При потере свойств, стилей или связей Go показывает заметки и спрашивает подтверждение. Swift обрабатывает `.canvas` в `Document.read` и `write` и предлагает `Export as JSON` через Share.
- **Владелец результата.** Импорт Pen создаёт новые файлы, поэтому проверяется появление результата и отсутствие изменений старого документа. JSON Canvas остаётся входным или выходным форматом документа. См. [сохранение](workspace.md#doc-03-сохранение-и-автосохранение).
- **Код и проверка.** [Go импорт](../../go/app/import_pen.go), [Go `Convert`](../../go/penimport/emit.go#L22), [Go тест совместимости](../../go/penimport/penimport_test.go), [Go JSON Canvas](../../go/jsoncanvas/canvas.go), [Go тесты JSON Canvas](../../go/jsoncanvas/jsoncanvas_test.go), [Swift импорт](../../Tenniarb/pen/PenImport.swift), [Swift `PenImportTests`](../../TenniarbTests/PenImportTests.swift), [Swift JSON Canvas](../../TenniarbTests/SceneJSONCanvasTests.swift).

### IO-05 Генерация текста из компонентов

- **Вход.** CLI `tenniarb gen FILE ELEMENT` и MCP `gen` генерируют результат шаблона элемента или экземпляра. CLI `tenniarb generate FILE ELEMENT` собирает экземпляры под выбранным элементом и может применить шаблон-обёртку. `-set name=value` задаёт параметры, `-template TEXT|@FILE` существует у `generate`.
- **Данные.** Шаблон читает параметры и слоты, разрешённые в контексте `entry`. Результат возвращается текстом. Ошибка пути, шаблона или подстановки приводит к диагностике. Вывод не записывает `.tenn`. Swift имеет движок шаблонов, Go CLI и MCP остаются за пределами Swift-порта.
- **Код и проверка.** [Go `gen`](../../go/cmd/tenniarb/gen.go), [Go `generate`](../../go/cmd/tenniarb/generate.go), [Go `generate_test`](../../go/cmd/tenniarb/generate_test.go), [Swift `SceneTemplate`](../../Tenniarb/scene/SceneTemplate.swift), [формат компонента](engine.md#lib-библиотеки-и-компоненты), [CLI и MCP](interfaces.md#api-cli-mcp-и-web).

### IO-06 Сравнение с Git и возврат к HEAD

- **Go.** `View > Compare with Git...` (`Cmd+Shift+G`). Нужен сохранённый путь в репозитории и версия файла в `HEAD`. Режим сравнивает текущий текст со снимком Git, заменяет контур отчётом, выделяет узлы и отображает статусы added/removed/changed/moved. Повтор команды закрывает режим.
- **Swift.** `View > Compare with Git` (`Cmd+Alt+G`) сравнивает и сцену, и классическую диаграмму. У сцены текст для сравнения - текст документа, у классики - печатный текст модели: отчёт и правки называют диапазоны в том тексте, который сравнили. Возврат классики разбирает исправленный печатный текст и заменяет содержимое модели одной операцией в том же store: undo-история, камера и выбор по именам остаются, undo возвращает рабочий текст. Возврат пишет к `HEAD` только выбранный узел: остальные правки файла остаются. Ошибка запуска или возврата показывается строкой на холсте окна; сцену с упавшей загрузкой сравнение не начинает и говорит об этом.
- **Инвариант.** Просмотр и выделение отчёта не меняют файл. Возврат меняет рабочую версию через операции документа и не очищает историю. Потерянный путь или ошибка Git не должны выдаваться за успешный возврат. Печатный текст классики может отличаться от файла форматированием: после возврата текст совпадает с HEAD по узлам, но не обязан совпадать по байтам.
- **Код и проверка.** [Go `startCompare`](../../go/app/compare.go#L75), [Go diff](../../go/diff/diff.go), [Go `diff_test`](../../go/diff/diff_test.go), [Go `TestCompareGit`](../../go/app/compare_gui_test.go), [Swift `toggleCompare`](../../Tenniarb/ViewController.swift#L1042), [Swift возврат одним undo](../../TenniarbTests/CompareTests.swift#L203).

### IO-07 Скопировать и открыть ссылку на место

- **Вход.** Go `Edit > Copy Link` (`Cmd+Alt+C`) и контекстные меню копируют ссылку на активный элемент и первый выбранный узел. `File > Open Link...` (`Cmd+Shift+O`), поле Goto Item и аргумент `tenniarb` открывают место. Swift создаёт и открывает ссылки через `ViewController` и `AppDelegate`; Copy Link есть в контекстных меню холста и панели Items. MCP `selection` отдаёт ссылку, `select` принимает её.
- **Формат.** `tenniarb://open?repo=...&path=...&el=...&node=...` именует клон по репозиторию. `home=1` задаёт путь от домашнего каталога. Текст `path#Element.Sub/node` несёт относительный путь без идентификатора клона. Индексы повторов, кавычки и части экземпляра имеют правила доступа, описанные в [формате ссылки](../links.md). Узел части экземпляра пишется `use/part`: в `path#Element/one/Title` `one` - имя `use`, а `Title` - узел содержимого компонента (у `use tpl as one` это `one/Card.Title`, потому что `Card` - item элемента `tpl`); `#n` считает повторы среди нарисованных соседей. Ссылка без `el` открывает корневой экран файла.
- **Результат.** Подходящий клон должен содержать файл. Отсутствующий элемент оставляет текущий выбор элемента. Отсутствующий узел открывает найденный элемент без выделения узла. Обе ошибки сообщаются пользователю. Ссылка на часть открывает ту копию `use`, которую называет путь: две копии одного компонента дают разные пути. Комментарии используют тот же путь: якорь части пишется `use/part`, пин стоит на коробке этой копии. Системная доставка схемы зависит от ОС и точки входа.
- **Swift.** `LinkOpen.target` отдаёт путь элемента и текст узла; холст выбирает узел по этому тексту через `selectNode` (`NodePath` или `use/part`) и показывает его, пины комментариев берут коробки из того же индекса. Не портировано: список известных клонов `repos.json` и вопрос о папке клона; в query `+` не превращается в пробел. Back/Forward не записывает части экземпляров и корневой экран: `CommentPaths.nodePath` и `NavigateResolve` знают только письменные узлы. Системная доставка схемы проверяется отдельно от разбора и разрешения ссылки.
- **Регистрация Go.** Пакет macOS объявляет `tenniarb` в `CFBundleURLTypes`, Linux объявляет `x-scheme-handler/tenniarb` в `.desktop` и регистрирует его при установке. В Windows проверенный вход идёт через аргумент приложения. Обработка системных событий требует оконной сверки для установленной версии `gowt`. [Упаковка macOS](../../go/packaging/macos.sh), [упаковка Linux](../../go/packaging/linux.sh), [доставка по ОС](../links.md#registering-the-scheme).
- **Код и проверка.** [Go `links_ui`](../../go/app/links_ui.go), [Go парсер](../../go/link/link.go), [Go `links_test`](../../go/app/links_test.go), [Swift `Links`](../../Tenniarb/links/Links.swift), [Swift `LinkOpenTests`](../../TenniarbTests/LinkOpenTests.swift), [MCP адаптер](../../go/mcpserver/links.go).

### IO-08 Комментарии и ответы агента

- **Go.** `View > Comment Mode`, кнопка комментариев или `C` включает режим размещения. Клик ставит якорь на элементе, узле или позиции. Escape отключает режим. `View > Comments...` показывает треды, клик по пину открывает диалог ответа, закрытия и повторного открытия. Область просмотра включает смонтированные файлы.
- **Swift.** `C` и контекстное `Add Comment…`, `View > Comments…` и `Show Resolved Comments` ведут в `CommentsController`. Сцена и классический холст имеют свои пути якоря. Показ комментариев частей экземпляров и смонтированного содержимого расходится с Go.
- **Данные.** Тред хранит документ, якорь, автора, время, текст, состояние и одноуровневые ответы в пользовательском каталоге, отдельно от `.tenn`. Новый Go-комментарий к смонтированному содержимому принадлежит файлу-владельцу. MCP перечисляет треды через `comments`, отвечает `reply`, закрывает `resolve` и ждёт события через `wait_comment`.
- **Код и проверка.** [Go размещение](../../go/app/comments_pins.go), [Go файл-владелец](../../go/app/comments_ui.go#L253), [Go модель и хранение](../../go/comments/comments.go), [Go/MCP тест монтирования](../../go/mcpserver/comments_test.go#L171), [Swift контроллер](../../Tenniarb/controllers/CommentsController.swift), [Swift `CommentsUITests`](../../TenniarbTests/CommentsUITests.swift), [протокол MCP](../mcp.md#comments).
