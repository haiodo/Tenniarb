# Библиотеки и движок

Этот раздел описывает наблюдаемые входы и проверки. Общие требования к совместимости и паритету заданы в [продуктовом контракте](product.md). Упомянутые тесты не означают проверенного равенства реализаций.

## LIB Библиотеки и компоненты

### LIB-01 Монтирование файла

- Вход: `element "alias" --from-file "path.tenn"` во входном документе или другом смонтированном файле. Путь разрешается относительно файла с командой и остаётся в корне workspace.
- Результат: содержимое корня подключённого файла доступно под именем монтирования. Исходная команда сохраняется в файле владельца, содержимое не вкладывается при обычном сохранении. Цикл, нечитаемый файл и выход из корня дают диагностику.
- Данные и проверка: Go `LoadIn`, `loader.mountFile` в [load.go](../../go/scene/load.go), [fromfile_test.go](../../go/scene/fromfile_test.go). Swift `SceneLoader.mountFile` в [SceneLoader.swift](../../Tenniarb/scene/SceneLoader.swift), [SceneLoaderTests.swift](../../TenniarbTests/SceneLoaderTests.swift). Связь: LIB-02, LIB-03, SCN-04.

### LIB-02 Контекст входного документа и имена

- Вход: загрузка файла через `LoadAuto` или свойство верхнего уровня `entry "../Design.tenn"`, относительное к файлу части. Загрузчик ищет входной документ и область видимости монтирования. Повторное монтирование одного файла допускает разные контексты разрешения.
- Результат: имя ищется в ближайшей области, затем в области монтирования. Неоднозначности и циклы проверяются диагностикой. Автопоиск Go ограничен восемью уровнями каталогов.
- Источники: Go `findEntry`, `Tree.Resolve` в [entry.go](../../go/scene/entry.go), [resolve.go](../../go/scene/resolve.go). Swift `SceneEntry.loadAuto`, `SceneResolve.resolve` в [SceneEntry.swift](../../Tenniarb/scene/SceneEntry.swift), [SceneResolve.swift](../../Tenniarb/scene/SceneResolve.swift). Проверки: [entry_test.go](../../go/scene/entry_test.go), [SceneEntryTests.swift](../../TenniarbTests/SceneEntryTests.swift), [SceneResolveTests.swift](../../TenniarbTests/SceneResolveTests.swift).

### LIB-03 Встроенные и установленные библиотеки

- Вход: `element ... --from-file "tenniarb-library://[owner/]name"`. Разрешение имени использует библиотечный поиск. Установленная копия перекрывает встроенную.
- Результат: загрузчик монтирует найденный файл. Ошибка имени или отсутствующей библиотеки возвращается диагностикой. Правка принадлежит исходному файлу библиотеки.
- Источники: Go `library.Default`, `loader.mountLibrary` в [library.go](../../go/library/library.go), [find.go](../../go/library/find.go), [load.go](../../go/scene/load.go). Swift `SceneLoader.mountLibrary` в [SceneLoader.swift](../../Tenniarb/scene/SceneLoader.swift). Проверки: [library_mount_test.go](../../go/scene/library_mount_test.go), [LibraryTests.swift](../../TenniarbTests/LibraryTests.swift). Web-разрешение этой схемы отдельно не подтверждено.

### LIB-04 Выбор, просмотр и перетаскивание компонента

- Вход Go: `Insert Component...`, выбор строки в picker, Return или двойной щелчок. Строку компонента панели Items можно перетащить на холст. Доступные компоненты и группы зависят от документа и библиотек.
- Результат: picker показывает preview, вставка создаёт `use` в документе. Drop записывает позицию в месте отпускания. Правка проходит через документ и undo. Пустой preview получает заглушку.
- Источники: `showComponentPicker`, `componentPreviewOf` в [outline_scene.go](../../go/app/outline_scene.go), [component_preview.go](../../go/app/component_preview.go), `takeComponentDrop` в [dnd.go](../../go/app/dnd.go). Проверки: `TestComponentBrowserRowsAndDrop` в [component_browser_test.go](../../go/app/component_browser_test.go), [component_gui_test.go](../../go/app/component_gui_test.go). Swift picker: [ComponentPickerController.swift](../../Tenniarb/controllers/ComponentPickerController.swift). Визуальное равенство и перенос drag между версиями не проверены. См. SCN-02.

### LIB-05 Параметры, экземпляры и слоты

- Вход: `kind Component`, `export let`, `use path as name`, а также `at`, `replace` и `slot` внутри соответствующих блоков. Параметры без обязательного значения дают ошибку.
- Результат: значения экземпляра перекрывают значения по умолчанию. Раскрытие создаёт дерево экземпляра и подставляет содержимое слотов. Исходное определение остаётся в своём файле.
- Источники: Go `loader.addParam`, `expander.use` в [load.go](../../go/scene/load.go), [expand.go](../../go/scene/expand.go), [params.go](../../go/scene/params.go). Swift [SceneExpand.swift](../../Tenniarb/scene/SceneExpand.swift), [SceneParams.swift](../../Tenniarb/scene/SceneParams.swift). Web `buildTennScene` в [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [params_test.go](../../go/scene/params_test.go), [slot_forward_test.go](../../go/scene/slot_forward_test.go), [SceneExpandTests.swift](../../TenniarbTests/SceneExpandTests.swift).

### LIB-06 Генерация по шаблону

- Вход: шаблон компонента, `tenniarb gen` или `generate` и переданные параметры. `gen` генерирует текст компонента, `generate` собирает текст экземпляров ниже элемента.
- Результат: текст выводится отдельно от визуального построения. Генерация не меняет источник. Ошибка не считается успешным результатом.
- Источники: `Tree.Render`, `Tree.RenderElement` в [template.go](../../go/scene/template.go), команды в [gen.go](../../go/cmd/tenniarb/gen.go), [generate.go](../../go/cmd/tenniarb/generate.go). Swift [SceneTemplate.swift](../../Tenniarb/scene/SceneTemplate.swift), web `renderTemplate` в [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [template_test.go](../../go/scene/template_test.go), [SceneTemplateTests.swift](../../TenniarbTests/SceneTemplateTests.swift).

### LIB-07 Добавление и открытие библиотеки

- Вход Go: `Element > Add Library...`, выбор одного файла внутри workspace. Вход Swift: `File > Add Library...`. Swift `File > Open Library` перечисляет смонтированные файлы активного документа и открывает выбранный файл в отдельном окне. Без библиотек пункт списка недоступен.
- Результат: добавление записывает монтирующий element в документ одной undo-операцией. Путь Go относителен документу, выход за workspace отклоняется. В Go поставляемые и установленные библиотеки открываются только для чтения. Обычная смонтированная библиотека владеет собственным текстом и правками.
- Источники: `addLibraryFile` в [outline_scene.go](../../go/app/outline_scene.go), [doccore.go](../../go/app/doccore.go), Swift `fillOpenLibrary` в [AppDelegate.swift](../../Tenniarb/AppDelegate.swift), `addLibrary` в [ViewController.swift](../../Tenniarb/ViewController.swift). Проверки: [library_readonly_test.go](../../go/app/library_readonly_test.go), [rest_gui_test.go](../../go/app/rest_gui_test.go). Swift read-only для поставляемых библиотек отдельно не проверен. См. LIB-01 и SCN-04.

## ENG Формат и движок

### ENG-01 Чтение и запись Tenn

- Вход: текст `.tenn`, команды, аргументы, строки, выражения и блоки. Парсер формирует дерево для модели и сцены. Диагностика указывает место ошибки.
- Результат: сохранение сохраняет незатронутые данные и выражения согласно [контракту](product.md#1-назначение-и-данные). Поведение комментариев и порядок каждой конструкции требуют отдельной проверки конкретного пути записи.
- Источники: Go использует внешний модуль `github.com/haiodo/tenn/go`, см. [go.mod](../../go/go.mod). Swift `TennParser` в [SceneLoader.swift](../../Tenniarb/scene/SceneLoader.swift), web [parser.ts](../../web/packages/core/src/parser.ts). Проверки: [compact_test.go](../../go/tenncorpus/compact_test.go), [TennGoldenTests.swift](../../TenniarbTests/TennGoldenTests.swift).

### ENG-02 Классический и сценовый профиль

- Вход: содержимое элемента определяет классическую диаграмму или сцену. Оба профиля Go строятся движком `go/scene`, классический профиль получает значения модели.
- Результат: раскладка и изображение относятся к выбранному элементу. Смешанный файл Swift открывает оба профиля движка сцены на сценовом холсте: профиль выбирается на экран, и вложенный элемент своего профиля не получает; классический получает значения модели своего файла, сценовый - вычислитель сцены. Модельный элемент ищется по нарисованному узлу, а не по строке пути: повторённое имя берёт свой элемент, точка в имени не делит путь. `source-index`/`target-index` считается валидным только целым (Go `parseIndex`); рендер сцены усекает дробное, удаление классического item читает целое - это поведение Go, а не паритетная ошибка. Строка маунта остаётся элементом `--from-file` главного файла, как в Go: значения модели для его items не подставляются, и элементы смонтированного файла хука не получают. Outline, Open Link и Back/Forward адресуют элемент путём файла и не подменяют модель документа; Open Link раскрывает свёрнутых родителей строки и прокручивает её в outline. Outline документа, сохраняемого из `sceneText`, пишет структурные правки в текст: новый элемент `element "Unnamed element: N" { }` в конец выбранного родителя или файла (нумерация как у Go `AddElement`), переименование строки и меню через `planRename` со ссылками, удаление диапазона элемента с детьми, дубликат текста элемента в конец родителя с тем же именем, как `Clone` и `DuplicateElement` Go, и Move Up/Down элемента среди соседей; каждая операция - один шаг Undo с текстом, деревом и строками. После добавления, дубликата и их redo новая строка показывается и выбирается; Undo добавления не оставляет выбор на исчезнувшем пути - холст заменяет недействительный путь путём первого показанного элемента, по нему выбирается строка; Move Up/Down, его Undo и redo держат выбор на перемещённом элементе по индексному пути элемента; путь передаётся до и после правки, поэтому сосед с тем же именем не перехватывает выбор. Cmd+D элемента берёт его только при фокусе в дереве; с фокуса холста в Swift пункт выключен - Go `cmdDuplicate` там дублирует сценовый узел, и этот путь не портирован. Контекстное меню outline дублирует строку под курсором без проверки фокуса: текст элемента у sceneText, клон модели у классики; клик по пустому месту снимает выбор. Пустой путь в `sceneNode(at:)` называет главный файл, поэтому элемент добавляется и в опустевший текст. Родитель и узел из смонтированного файла отклоняются сообщением, основной текст остаётся прежним. Cut/paste/drag строк и Move Into из строки outline не включены. Правки классического элемента на холсте (`title`, `pos`) пишут `sceneText` и возвращаются Undo; удаление классического item убирает и связи, которые его называют, одним шагом Undo, как `GetRelatedItems` у Go, а сценовый item удаляет только узел, как Go `deleteSceneNode`.
- Источники: Go `Tree.Build` в [build.go](../../go/scene/build.go), [classic.go](../../go/scene/classic.go), `GetRelatedItems` в [element_model.go](../../go/model/element_model.go), `AddElement`/`DuplicateElement`/`MoveElement` в [element.go](../../go/editor/element.go). Swift [SceneClassic.swift](../../Tenniarb/scene/SceneClassic.swift), `SceneCanvasView.show` в [SceneCanvasView.swift](../../Tenniarb/SceneCanvasView.swift), `classicValues` и `classicContext` в [SceneValues.swift](../../Tenniarb/scene/SceneValues.swift), `Document.classicValues`, `addSceneElement`, `deleteSceneElement`, `duplicateSceneElement` и `moveSceneElement` в [Document.swift](../../Tenniarb/document/Document.swift), `SceneCanvasView.delete` в [SceneCanvasView.swift](../../Tenniarb/SceneCanvasView.swift), web `buildTennScene` в [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [classic_test.go](../../go/scene/classic_test.go), [SceneParityTests.swift](../../TenniarbTests/SceneParityTests.swift), `SceneDocumentTests.testMixedDocumentDrawsEachElementByItsProfile`, `SceneDocumentTests.testMixedClassicValuesFollowRepeatsAndDottedNamesButNotMounts`, `SceneDocumentTests.testAnElementInsideAMountGetsNoClassicValues`, `SceneDocumentTests.testAClassicElementAddedToASceneReadsValuesWithoutReopen`, `SceneDocumentTests.testAddElementToAMixedDocumentWritesTheText`, `SceneDocumentTests.testAddElementUnderASceneRowAndIntoASceneOnlyDocument`, `SceneDocumentTests.testOutlineEditsRefuseAMount`, `SceneDocumentTests.testDeleteElementRemovesTheTextAndOneUndoRestoresIt`, `SceneDocumentTests.testDeleteOfAMountRowKeepsTheMountedFile`, `SceneDocumentTests.testDuplicateElementCopiesItsTextAndOneUndoRestoresIt`, `SceneDocumentTests.testMoveElementSwapsTheTextAndOneUndoRestoresIt`, `SceneDocumentTests.testDuplicateElementOnASceneOnlyDocumentCopiesTheText`, `SceneDocumentTests.testDeleteElementOnASceneOnlyDocumentRemovesTheRange`, `SceneDocumentTests.testMoveElementOnASceneOnlyDocumentSwapsTheText`, `SceneDocumentTests.testMoveElementEditSwapsNestedElements`, `SceneDocumentTests.testOutlineEditsSurviveSaveAndReopen`, `SceneDocumentTests.testDeleteOfTheOnlyElementLeavesAnEmptyTextThatTakesAnElement`, `SceneDocumentTests.testMoveElementSwapsANestedElement`, `SceneDocumentTests.testAddUndoDropsTheVanishedRowSelection`, `SceneDocumentTests.testRenameOfTheSecondOfTwoEqualNamesKeepsTheSecond`, `SceneDocumentTests.testDuplicateSelectsTheCopy`, `SceneDocumentTests.testMoveUndoKeepsTheMovedRowSelected`, `SceneDocumentTests.testMovePastALiteralNameKeepsTheMovedElementSelected`, `SceneDocumentTests.testOutlineMenuOnEmptySpaceDeselectsTheRow`, `SceneDocumentTests.testClassicOutlineDuplicateUsesTheRowNotTheFocus`, `SceneDocumentTests.testNestedMoveKeepsTheMovedRowSelectedThroughUndo`, `SceneDocumentTests.testTheRowNameOfASceneElementGoesIntoTheText`, `SceneDocumentTests.testRenameOfAClassicElementInAMixedDocumentWritesTheText`, `SceneDocumentTests.testAddElementShowsAndSelectsTheNewRow`, `SceneCanvasEditTests.testAStaleElementPathShowsTheFirstElementUnderItsOwnPath`, `SceneCanvasEditTests.testAClassicElementOfAMixedDocumentKeepsItsEditInTheText`, `SceneCanvasEditTests.testClassicDeleteRemovesTheLinksThatNameTheItem`, `SceneCanvasEditTests.testSceneDeleteLeavesTheLinksThatNameTheItem`, `SceneCanvasEditTests.testDeleteUsesWrittenIntegerLinkIndexes`, `SceneCanvasEditTests.testDeleteMergesTouchingRangesInOneLine`, `SceneCanvasEditTests.testDeleteKeepsACommandBetweenTheItemAndItsLink`, `SceneDocumentTests.testOpenLinkOpensACollapsedParentOfTheRow`, `SceneDocumentTests.testOpenLinkOpensACollapsedParentOfAClassicRow`. См. CLS и SCN.

### ENG-03 Загрузка монтирований в web

- Вход: `buildTennScene(element, options)`, где `SceneLoadOptions.file` задаёт путь источника, а `readFile` передаёт текст соседнего файла. Вызывающая сторона предоставляет файлы.
- Результат: `Loader` кэширует прочитанный файл на загрузку. Цикл, отсутствие файла и выход пути из корня создают диагностику. Это не операция сохранения.
- Источники: `SceneLoadOptions`, `Loader`, `addElement` в [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [scene.test.ts](../../web/packages/render/test/scene.test.ts), [scene-parity.test.ts](../../web/packages/render/test/scene-parity.test.ts). Поддержка библиотечной схемы web отдельно не подтверждена.

### ENG-04 Выражения и диагностика

- Вход: выражения `$()` и `${...}` в свойствах, параметры экземпляра и контекст сцены. Вычислитель предоставляется вызывающей стороной.
- Результат: построение использует вычисленные значения, сохраняя исходные выражения. Ошибки синтаксиса и недопустимые результаты попадают в диагностику. Классические значения передаются через отдельный контекст модели. В классическом профиле `width`, `height` и `utils.textSize` выражения отвечают коробка сцены и меритель вызывающей стороны.
- Диагностика: одинаковые позиция, severity и текст хранятся один раз, строки сравниваются по байтам UTF-8. Список загрузки стабильно сортируется по файлу, строке и колонке. Предупреждения остаются в списке и не входят в `fatalCount`. Каждое построение отдельно учитывает все свои ошибки, включая уже записанные; повторный экспорт сообщает ту же ошибку.
- Источники: Go [params.go](../../go/scene/params.go), [exprcheck.go](../../go/scene/exprcheck.go), [context.go](../../go/scene/context.go). Swift [SceneEval.swift](../../Tenniarb/scene/SceneEval.swift), web `evalCode` в [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [exprcheck_test.go](../../go/scene/exprcheck_test.go), [context_test.go](../../go/scene/context_test.go), [SceneParityTests.swift](../../TenniarbTests/SceneParityTests.swift), [SceneClassicTests.swift](../../TenniarbTests/SceneClassicTests.swift).

### ENG-05 Раскладка, стиль и изображение

- Вход: построение элемента с позициями, размерами, стилями, узлами и связями. Сцена раскрывает экземпляры, вычисляет свойства, применяет стили и раскладку, затем строит изображение.
- Результат: геометрия и порядок рисования определяют изображение и попадание. Исходный `.tenn` при построении не меняется.
- Источники: Go `Tree.Build`, [layout.go](../../go/scene/layout.go), [styles.go](../../go/scene/styles.go). Swift [SceneBuild.swift](../../Tenniarb/scene/SceneBuild.swift), web [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [scene-parity.test.ts](../../web/packages/render/test/scene-parity.test.ts), [SceneParityTests.swift](../../TenniarbTests/SceneParityTests.swift), [main_test.go](../../go/cmd/tennlayout/main_test.go). Геометрические голдены не подтверждают пиксельное равенство.

### ENG-06 Тело, изображения и маршруты связей

- Вход: `body`, Markdown, изображения и связи узлов в документе. Пути и концы разрешаются в контексте сцены.
- Результат: построение создаёт текст, изображение и линии. Недоступные ресурсы и неверные пути дают диагностику соответствующего загрузчика.
- Источники: Go [body.go](../../go/scene/body.go), [image.go](../../go/scene/image.go), [linkroute.go](../../go/scene/linkroute.go). Swift [SceneBody.swift](../../Tenniarb/scene/SceneBody.swift), [SceneLink.swift](../../Tenniarb/scene/SceneLink.swift), web [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [bodylink_test.go](../../go/scene/bodylink_test.go), [image_scene_test.go](../../go/scene/image_scene_test.go), [linkroute_test.go](../../go/scene/linkroute_test.go), [SceneBodyTests.swift](../../TenniarbTests/SceneBodyTests.swift).

### ENG-07 Анимация

- Вход: определения `animation`, кадры и применение к узлам. Построение статичной сцены использует первый кадр.
- Результат: Go и Swift имеют код анимаций, возможности воспроизведения и экспорта проверяются отдельно. В web transitions и CSS `@keyframes` не перенесены.
- Источники: Go [anim.go](../../go/scene/anim.go), Swift [SceneAnimation.swift](../../Tenniarb/scene/SceneAnimation.swift), web [scene-tenn.ts](../../web/packages/render/src/scene-tenn.ts). Проверки: [SceneAnimationTests.swift](../../TenniarbTests/SceneAnimationTests.swift), [scene.test.ts](../../web/packages/render/test/scene.test.ts).

### ENG-08 Исторический черновик

- [tenn-scene.md](tenn-scene.md) содержит решения, предложения и исторические состояния. Разделы 2, 9 и 12 описывают ранние ограничения, раздел 13 помечает анимацию как ожидающую подтверждения. Эти записи не доказывают текущее отсутствие портов.
- При расхождении применяются [правила разрешения](README.md#разрешение-расхождений). Новое требование и его приёмку фиксируют до реализации. Существующие тесты и код являются доказательствами состояния, а не автоматическим решением спорной нормы.
