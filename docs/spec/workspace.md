# Рабочее пространство

[Дерево функций](README.md#дерево-функций) · [Контракт документа](product.md#2-документ-и-редактирование) · [Паритет Swift](swift-parity.md)

## DOC Документы и окна

### DOC-01 Запуск и новый документ

- **Go.** `tenniarb [FILE.tenn | LINK ...]`, системное открытие файла или `File > New` (`Cmd+N`). `Shell.start` сначала открывает файлы, затем восстанавливает черновики без имени, при отсутствии окон создаёт `Untitled` и обрабатывает ссылки. `New` создаёт новый ID черновика и окно, сохраняя существующие окна.
- **Swift.** Системный запуск и `File > New` (`Cmd+N`) идут через AppKit и `NSDocumentController`. `Document.makeWindowControllers` создаёт окно с контроллером. `Info.plist` регистрирует `.tenn` как `Owner`, `.canvas` как `Alternate` и URL-схему `tenniarb`. URL маршрутизирует `AppDelegate`.
- **Web.** Жизненный цикл документа принадлежит странице. Viewer принимает `?file=`, выбор файла или drag-and-drop. Editor получает `text` и вызывает `onChange` после сохранённой в сессии операции. См. [публичный API](interfaces.md#api-cli-mcp-и-web).
- **Код и проверка.** [Go `Shell.start` и `newDocument`](../../go/app/shell.go#L95), [Go `TestShell`](../../go/app/shell_gui_test.go), [Swift типы документов](../../Tenniarb/Info.plist#L9), [Swift URL](../../Tenniarb/Info.plist#L74), [Swift `makeWindowControllers`](../../Tenniarb/document/Document.swift#L157), [Web viewer](../../web/packages/viewer/src/main.ts), [Web `mount`](../../web/packages/editor/src/mount.ts#L27).

### DOC-02 Открытие, повторный вход и последние файлы

- **Go.** `File > Open...` (`Cmd+O`) открывает диалог с множественным выбором из папки текущего файла. Уже открытый путь активирует окно. Чистое активное окно без имени переиспользуется, в остальных случаях создаётся новое. Ошибка чтения отображается в окне. `File > Open Recent` хранит до десяти путей без дублей, `Clear Menu` очищает историю. Окно именованного документа восстанавливает сохранённое положение с учётом доступного экрана.
- **Swift.** `File > Open…` (`Cmd+O`), `File > Open Recent > Clear Menu` и переключение окон через `Window` использует `NSDocumentController` и AppKit. Замена текущего окна и восстановление положения требуют отдельной сверки.
- **Связи.** `Open Link` ищет документ через другую точку входа. Мастер и подключённые файлы имеют собственные пути и жизненный цикл. [Ссылки и импорт](interchange.md#io-обмен-ссылки-и-совместная-работа), [монтирование](engine.md#lib-библиотеки-и-компоненты).
- **Код и проверка.** [Go `openDialog`](../../go/app/window_file.go#L70), [Go `Shell.openPath`](../../go/app/shell.go#L182), [Go `docstate_test`](../../go/app/docstate_test.go), [Swift File menu](../../Tenniarb/Application.swift#L143).

### DOC-03 Сохранение и автосохранение

- **Go.** `File > Save` (`Cmd+S`) завершает правку на холсте и сохраняет изменённые монтирования. Для документа без имени открывает `Save As...` (`Cmd+Shift+S`). Перед заменой версии, изменённой на диске, запрашивает подтверждение. При потере возможностей JSON Canvas выход `.canvas` требует отдельного подтверждения. `writeFile` записывает атомарно, обновляет штамп и снимает признак правки.
- **Go без команды.** Человеческая правка запускает запись после двух секунд тишины. Изменённый извне файл остаётся на диске до решения пользователя, а документ без имени попадает в хранилище черновиков. Агентский таймер в десять секунд описан в [интерфейсах](interfaces.md#api-cli-mcp-и-web).
- **Swift.** `File > Save…` (`Cmd+S`) и `Save As…` (`Cmd+Shift+S`) идут через `NSDocument`. `Document.write` выбирает формат по выходу, сохраняет сценовый текст атомарно и обновляет штамп. Правка монтирования из мастера расходится с Go.
- **Код и проверка.** [Go `save`, `writeFile`, `autosaveNow`](../../go/app/docops.go#L30), [Go автосохранение и файл](../../go/app/gui_test.go), [Go `.canvas`](../../go/app/canvas_test.go), [Swift `Document.write`](../../Tenniarb/document/Document.swift#L1046), [Swift сохранение](../../TenniarbTests/PersistenceTests.swift).

### DOC-04 Перечитать файл и обработать конфликт

- **Go.** `File > Reload` (`Cmd+R`) действует для именованного файла. При наличии правок спрашивает, можно ли их отбросить. Опрос основного файла перечитывает чистый документ, а для изменённого предлагает подтверждение. Отказ сохраняет правки и выставляет конфликт. Успешная перезагрузка восстанавливает выбор, раскрытие дерева и камеру. Ошибка остаётся баннером.
- **Swift.** `File > Reload` (`Cmd+R`) и опрос внешних изменений идут через `revert(toContentsOf:)`: `File > Revert to Saved` остаётся у AppKit. Для чистого документа проверяются штамп монтирований и основного файла. Для изменённого показывается вопрос Go (`File changed on disk`, `"<имя>" was changed by another program. Discard your unsaved changes and reload it?`); отказ сохраняет текст и выставляет `conflictOnDisk`, и о версии файла спрашивают один раз. Пока файл на диске не тот, что знает документ, autosave (`save(to:ofType:for:completionHandler:)` с `.autosave*`, `autosave(withImplicitCancellability:)`) не пишет ничего и возвращает `NSUserCancelledError`, а не успех: иначе AppKit записал бы `NSChangeAutosaved`. `hasUnautosavedChanges` сравнивает текст с последним чтением или записью (`sceneText`/`savedSceneText`, `toTennStr()`/`savedText`) сверх счётчика AppKit; поэтому закрытие окна и выход спрашивают как ручное сохранение (`Overwrite it with your version?`) и при отказе отменяются, а undo к сохранённому тексту считается чистым. Ручное сохранение при том же условии тоже спрашивает и при отказе завершается `NSUserCancelledError`, не записав файл. `File > Reload` для изменённого документа спрашивает `Reload`, `Discard your unsaved changes and reload the file?`; успех перечитывает файл, снимает флаг и очищает undo. Чтение или запись файла флаг снимает: версия на диске становится известной документу. Версию, которая не читается или не парсится, документ не принимает: сообщение в баннере, прежний текст, undo и конфликт остаются, а сама версия считается обработанной, чтобы вопрос не повторялся; сохранение при этом всё равно спрашивает перед перезаписью, потому что принятая версия не сдвинулась. Выбор и текст вопросов - `DiskQuestion.poll`/`command`/`overwrite`; само окно вопроса тестами не проверено.
- **Код и проверка.** [Go `poll`, `reload`, `reloadCommand`](../../go/app/window_file.go#L81), [Go `save`, `autosaveNow`](../../go/app/docops.go#L30), [Go правило выбора действия](../../go/app/dirty_test.go), [Swift `pollExternalChanges`](../../Tenniarb/document/Document.swift#L828), [Swift `save(to:ofType:for:completionHandler:)`](../../Tenniarb/document/Document.swift#L982), [Swift `hasUnautosavedChanges`](../../Tenniarb/document/Document.swift#L1034), [Swift тесты внешних изменений](../../TenniarbTests/PersistenceTests.swift#L223).

### DOC-05 Закрытие, выход и восстановление после сигнала

- **Go.** `File > Close Window` (`Cmd+W`) или `Quit` (`Cmd+Q`, системное меню на macOS). Чистое окно закрывается. Именованный изменённый документ сохраняется, ошибка останавливает закрытие. Закрытие изменённого `Untitled` предлагает сохранить, отбросить или отменить. Выход приложения оставляет такой документ для следующего запуска.
- **Go при SIGTERM или SIGINT.** Приложение записывает снимки несохранённых файлов и монтирований в каталог восстановления. При следующем запуске пользователь может открыть версии как черновики. Для `Untitled` используется отдельное хранилище. `make install` завершает работающее приложение, прокси и сервис.
- **Swift.** `File > Close`, системный `Quit`, закрытие последнего окна через `AppDelegate`. Обработка сигнала сохраняет текст именованных изменённых документов. При восстановлении документ открывается с изменением, которое можно отменить. Покрытие восстановления монтирований отличается от Go.
- **Код и проверка.** [Go `confirmDiscard`](../../go/app/docops.go#L211), [Go `Recovery`](../../go/app/recovery.go), [Go выбор при закрытии](../../go/app/docstate_test.go), [Go восстановление](../../go/app/recovery_test.go), [Swift `keepUnsavedWork` и `restoreRecovery`](../../Tenniarb/AppDelegate.swift#L101), [Swift `RecoveryTests`](../../TenniarbTests/RecoveryTests.swift).

## NAV Навигация и панели

### NAV-01 Контур документа и выбранный элемент

- **Вход.** Выбери строку дерева слева. Go переводит холст, Items и инспектор на выбранный элемент. При возврате к посещённой сцене восстанавливает сохранённую камеру. Tab из дерева запускает создание на холсте там, где контекст допускает правку. Swift строит контур дерева в `OutlineSidebarController`, а выбор меняет отображаемый элемент в `ViewController`.
- **Web.** `mount` принимает контейнер `outline`, а `element` задаёт исходный путь `A/B`. В readonly остаётся навигация. Viewer использует собственный список элементов и hash адреса.
- **Связи и проверки.** Структурные правки дерева описаны в [редактировании](editing.md). [Go `window_canvas.go`](../../go/app/window_canvas.go), [Go `nav_gui_test`](../../go/app/nav_gui_test.go), [Swift контур](../../Tenniarb/controllers/OutlineSidebarController.swift), [Web `outline`](../../web/packages/editor/src/outline.ts), [Web тест](../../web/packages/editor/test/outline.test.ts).

### NAV-02 Items, Components и выбор на холсте

- **Go.** Кнопка `Items` на панели окна открывает список для текущего элемента. `itemRows` выбирает обычные строки диаграммы, узлы сцены или компоненты. Кнопка смены режима переводит в браузер компонентов. Строка синхронизирует выбор на холсте. `+` на строке сцены доступен записанному узлу, а для `use` зависит от доступного слота.
- **Swift.** `OutlineSidebarController` строит секции Items и Components, показывает превью компонента и синхронизирует сценовый выбор. Точки вставки и различия drag-and-drop описаны в [библиотеках](engine.md#lib-библиотеки-и-компоненты).
- **Код и проверка.** [Go `itemRows`](../../go/app/items.go#L349), [Go условия для `+`](../../go/app/items.go#L183), [Go `itemsEntries`](../../go/app/items_menu.go), [Go тесты меню Items](../../go/app/items_menu_test.go), [Swift `SceneItemsDelegate`](../../Tenniarb/controllers/OutlineSidebarController.swift#L313).

### NAV-03 Поиск и история

- **Go.** `Navigate > Goto Item...` (`Cmd+F`) переводит фокус в строку macOS и открывает popover на Windows/Linux. `searchTo` ищет item в выбранном классическом элементе. Повтор запроса по Return выбирает следующее совпадение. Вставленная ссылка запускает открытие места. Решение сцены через поиск item отдельно сверяется. `Navigate > Back` и `Forward` (`Cmd+[` и `Cmd+]`) восстанавливают элемент и сохранённый выбор, пропуская удалённые цели. Редактор текста блокирует переход до завершения правки.
- **Swift.** `Navigate > Goto Item` (`Cmd+F`) открывает поиск классических узлов в выбранном элементе. `Back` и `Forward` обслуживает `NavigateHistory`; запись возвращает на экран элемент и узел: камера сцены центрируется, если центр коробки узла вне вида (`revealSelection`), классика центрирует первый item, если его коробка не помещается целиком (`revealActiveItem`), `Show on Canvas` в сравнении с Git возвращает узел так же, через `revealSelection`; строка элемента прокручивается в outline, свёрнутые родители раскрываются; зум не меняется. Обычный выбор мышью reveal не запускает: камерой управляет показ элемента, прокрутка остаётся на месте. Поведение списка результатов сцены отдельно проверяется.
- **Web.** `EditorHandle.gotoItem()` открывает поиск текущего элемента, стрелки выбирают результаты. Браузерная история viewer относится к адресу выбранного элемента.
- **Код и проверка.** [Go `searchTo`](../../go/app/search.go#L65), [Go `navGo`](../../go/app/navpanel.go), [Go история](../../go/app/navhist_test.go), [Swift меню Navigate](../../Tenniarb/Application.swift#L319), [Swift поисковый контроллер](../../Tenniarb/views/SearchBoxController.swift), [Swift история](../../Tenniarb/controllers/NavigateHistory.swift), [Web поиск](../../web/packages/editor/test/search.test.ts).

### NAV-04 Панели, контекстное меню и быстрые стили

- **Go.** `View > Toggle Sidebar`, `Toggle Inspector`, `Toggle Code` используют `Cmd+Alt+S`, `Cmd+Alt+I`, `Cmd+Shift+Y`. Те же действия доступны в панели окна. `View > Quick Style Panel` (`Cmd+E`) открывает быстрые действия выбранного узла. Правый клик выбирает меню холста, дерева, списка Items или текста. Наполнение зависит от вида элемента, выбора, доступности правки и подрежима.
- **Swift.** Точки входа панелей задают `OutlineSidebarController`, `EditorViewController` и контроллер инспектора. Состав Go `View` и его клавиши автоматически на Swift не распространяются.
- **Web.** Хост передаёт контейнеры `outline`, `properties` и `toolbar`. `readonly` оставляет панорамирование, масштаб и навигацию. Контекстные команды задаёт `menu.ts`.
- **Код и проверка.** [Go `menus` и `contextMenus`](../../go/app/menus.go#L147), [Go toolbar](../../go/app/window_toolbar.go), [Go быстрые действия](../../go/app/quick.go), [Swift редактор окна](../../Tenniarb/controllers/EditorViewController.swift), [Web меню](../../web/packages/editor/src/menu.ts), [Web сессия](../../web/packages/editor/test/session.test.ts). Внешний вид меню отдельно проверяется в окне.

### NAV-05 Камера, режимы и клавиатура

- **Go.** `View > Zoom In`, `Zoom Out`, `Reset Zoom`, `Zoom to Fit` используют `Cmd+=`, `Cmd+-`, `Cmd+0`, `Cmd+9`. `Zoom to Selection` центрирует выбранное содержимое. Колесо панорамирует, Shift меняет направление, Command масштабирует вокруг указателя. Панель окна даёт кнопки изменения масштаба и подгонки. Команды на Windows/Linux используют Ctrl вместо Cmd.
- **Swift.** `View > Zoom In`, `Zoom Out`, `Reset Zoom`, `Zoom to Fit` (`Cmd+9`) и `Zoom to Selection` меняют камеру активного сценового холста. Fit вписывает весь экран в видимую область. Selection центрирует первый выбранный нарисованный узел и берёт 10% запаса, как Go. Пустой или вырожденный выбор оставляет камеру. Fit и Selection идут через контроллер окна: фокус в Items или инспекторе не отнимает команду у холста. Сцена поддерживает колесо, Shift, Command и pinch.
- **Режимы.** Режим комментариев, анимация и сравнение с Git меняют поведение холста. См. [редактор сцены](editing.md#scn-сцена-и-её-редактор) и [совместную работу](interchange.md#io-обмен-ссылки-и-совместная-работа).
- **Код и проверка.** [Go `onScroll` и `zoomToSelection`](../../go/app/sceneview_camera.go), [Go камера GUI](../../go/app/camera_gui_test.go), [Swift камера](../../Tenniarb/SceneCanvasView.swift#L1259), [Swift геометрия камеры](../../TenniarbTests/SceneCanvasEditTests.swift#L963), [Web `EditorHandle`](../../web/packages/editor/src/mount.ts#L55).
