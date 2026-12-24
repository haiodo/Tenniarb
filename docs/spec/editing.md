# Редактирование диаграмм и сцен

Общие требования к документу и undo заданы в [продуктовом контракте](product.md#2-документ-и-редактирование). Здесь перечислены конкретные входы, условия и проверки. Визуальный результат и паритет не подтверждаются одним наличием кода.

## CLS Классическая диаграмма

### CLS-01 Элементы дерева

- Go: `Element > New Element`, `New Top-Level Element`, `Duplicate Element`, `Delete Element`, `Rename`, `Move Up/Down`. Новый элемент выбирается после создания. Вложенное добавление у корня создаёт верхний элемент.
- Изменения идут через сессию документа и участвуют в undo. Swift предлагает добавление и удаление через панель outline. Web `EditorSession` поддерживает операции дерева и отдельный undo.
- Источники: Go [menus.go](../../go/app/menus.go), `addElement` в [outline.go](../../go/app/outline.go). Swift [OutlineSidebarController.swift](../../Tenniarb/controllers/OutlineSidebarController.swift). Web [session.ts](../../web/packages/editor/src/session.ts), [outline.ts](../../web/packages/editor/src/outline.ts). Проверки: [outline.test.ts](../../web/packages/editor/test/outline.test.ts). Паритет всех пунктов меню не проверен.

### CLS-02 Добавление item и связи

- Go: `Edit > Add > New Item`, `New Linked Item`, `Linked Styled Item`. При выборе item связанный вариант создаёт исходящую связь, styled-вариант копирует свойства.
- Go, Swift и Web: Tab на classic canvas при выбранном item добавляет новый item ребёнком diagram и исходящую Link от прежнего выбранного, затем выбирает новый item; повторный Tab продолжает цепочку. Option+Tab копирует свойства прежнего выбранного item. При пустом выборе добавляется свободный item без Link. Каждый Tab - один undo для item и Link, существующие стили не меняются.
- Go и Web, Outline: Tab добавляет top-level `Untitled N` без parent item и Link и отдельный undo. Swift в Outline вызывает тот же `addNewItem`, что и на холсте, то есть со связью.
- Перетаскивание с Ctrl на macOS или Ctrl+Alt при PC-раскладке от выбранного item к другому item создаёт связь при отпускании. Связь на себя не создаётся. Источник документа владеет новыми item и связью, операция доступна для undo.
- На macOS Ctrl с левой кнопкой начинает рисование связи без открытия контекстного меню. Правая кнопка и вызов меню с клавиатуры сохраняют контекстное меню. Проверка требует нативного события мыши.
- Источники: Go [items.go](../../go/editor/items.go), [input.go](../../go/editor/input.go). Swift `addTopItem`, `addNewItem` в [SceneDrawView.swift](../../Tenniarb/SceneDrawView.swift). Web [session.ts](../../web/packages/editor/src/session.ts). Проверки: [scenario_test.go](../../go/editor/scenario_test.go), [SceneDrawViewCommandTests.swift](../../TenniarbTests/SceneDrawViewCommandTests.swift), [session.test.ts](../../web/packages/editor/test/session.test.ts).

### CLS-03 Выбор и попадание

- Вход: щелчок по item или связи, модификатор выбора, рамка выделения и контекстное меню холста. Пустой щелчок снимает выбор. Правый щелчок выбирает объект под курсором, если он ещё не выбран.
- В классической диаграмме щелчок по нарисованной линии выбирает связь, а её траектория подсвечивается. Прямые, ломаные, quad и elbow используют ту же геометрию, что и рисунок.
- Результат: последующие команды действуют на выбранные объекты. Выбор сам по себе не меняет файл и не требует undo. Порядок попадания зависит от геометрии и порядка рисования.
- Источники: Go `Session` в [input.go](../../go/editor/input.go), [menu.go](../../go/editor/menu.go). Swift [SceneDrawView.swift](../../Tenniarb/SceneDrawView.swift), web [selection.ts](../../web/packages/editor/src/selection.ts). Проверки: [session_test.go](../../go/editor/session_test.go), [session.test.ts](../../web/packages/editor/test/session.test.ts). Визуальный порядок попадания отдельно не проверен.

### CLS-04 Перемещение, размер и порядок

- Вход: перетаскивание и стрелки на холсте, Shift+стрелка или Command+стрелка для изменения размера. Go `Edit > Arrange` меняет порядок и слой.
- Go на macOS: при перетаскивании карточки Direct-холст сохраняет изображение и тени. Проверка производительности: повторить маршрут на одном дисплее и сравнить FPS, p95 и p99 интервалов кадров.
- Результат: позиция или размер записываются в документ. Перемещение жестом объединяется в undo. Порядок рисования и свойство слоя являются разными операциями.
- Источники: Go [input.go](../../go/editor/input.go), [orders.go](../../go/editor/orders.go). Swift [SceneDrawView.swift](../../Tenniarb/SceneDrawView.swift), web [session.ts](../../web/packages/editor/src/session.ts). Проверки: [orders_test.go](../../go/editor/orders_test.go), [session.test.ts](../../web/packages/editor/test/session.test.ts). Web ограничивает изменение порядка одним выбранным item.

### CLS-05 Удаление, дублирование и буфер

- Вход: `Edit > Delete`, `Duplicate`, `Cut`, `Copy`, `Paste`, а также соответствующие контекстные команды. Операция применяется к текущему выбору.
- Результат: удаление учитывает связанные линии. Копирование набора включает связи между выбранными item, вставка переназначает концы. Изменение модели является undo-шагом, сохранение пишет результат в документ.
- Источники: Go `DeleteSelection`, `Duplicate` в [items.go](../../go/editor/items.go). Swift [SceneDrawView.swift](../../Tenniarb/SceneDrawView.swift), web [session.ts](../../web/packages/editor/src/session.ts). Проверки: [session_test.go](../../go/editor/session_test.go), [OperationsTests.swift](../../TenniarbTests/OperationsTests.swift), [session.test.ts](../../web/packages/editor/test/session.test.ts).

### CLS-06 Заголовок, тело, значение и свойства

- Вход: `Edit > Edit Title`, `Edit Body`, `Edit Value`, inline-редактор или инспектор. Enter, Shift+Enter и Option+Enter вызывают соответствующие редакторы в Swift.
- Результат: имя, `body` или выбранное поле значения записываются операцией модели. Для вложенного `body` без `text` редактор тела оставляет блок без изменения. Свойства редактируются в контексте текущего выбора.
- Go: Shift+Enter на выбранной карточке открывает многострочный редактор тела без падения приложения, включая macOS. Проверка: GUI-сценарий с открытием редактора, вводом и отменой на macOS.
- Источники: Go [edit.go](../../go/editor/edit.go), Swift [SceneDrawView.swift](../../Tenniarb/SceneDrawView.swift), [InspectorController.swift](../../Tenniarb/controllers/InspectorController.swift), web [session.ts](../../web/packages/editor/src/session.ts). Проверки: [session_test.go](../../go/editor/session_test.go), [InspectorTests.swift](../../TenniarbTests/InspectorTests.swift), [session.test.ts](../../web/packages/editor/test/session.test.ts).

### CLS-07 Выравнивание и массовые операции

- Вход: команды выравнивания и `Edit > Show Edit Box` при выбранных объектах. Операция применяется к соответствующему набору выбора.
- Результат: изменённые свойства принадлежат выбранным объектам документа и доступны для undo. Условия отдельных вариантов меню следует сверять с текущим выбором.
- Источники: Go [items.go](../../go/editor/items.go), [menus.go](../../go/app/menus.go). Web [session.ts](../../web/packages/editor/src/session.ts). Проверки: [session.test.ts](../../web/packages/editor/test/session.test.ts). Полное соответствие Swift и визуальная доступность не проверены.

### CLS-08 Layout, стили и изображение

- Вход Go: контекстное меню пустого места > `Test layout`. При выборе item доступны подменю `Style` и `Quick Style`. Для одного выбранного item доступно `Attach image`.
- Результат: Test layout пересчитывает позиции. Style применяет именованный стиль или создаёт новый, Quick Style меняет свойство. Attach image читает PNG, JPEG или GIF и сохраняет данные изображения в документе. Изменения модели поддерживают undo.
- Источники: `CanvasEntries`, `StyleEntries` в [menu.go](../../go/editor/menu.go), `testLayout` в [quick.go](../../go/app/quick.go), `attachImage` в [itemhtml.go](../../go/app/itemhtml.go), `PNGBase64` в [image.go](../../go/app/image.go). Проверки: [styles_test.go](../../go/editor/styles_test.go), [image_test.go](../../go/app/image_test.go). См. ENG-06.

## SCN Сцена и её редактор

### CLS/SCN Создание и изменение прямоугольника

- Go и Swift показывают в верхнем тулбаре команду `Draw Rectangle`. Она включает одноразовый режим рисования на пустом месте холста, не меняя обычный клик и перетаскивание в режиме выбора.
- Протягивание показывает контур будущего прямоугольника. Отпускание создаёт выделенный прямоугольник заданных размеров и позиции одной операцией undo; обратное направление протягивания допустимо. Одиночный клик ничего не создаёт. Escape отменяет рисование без изменения документа и возвращает обычный режим; после создания обычный режим также возвращается.
- Заливка нового прямоугольника в обеих версиях и обоих профилях - `#d9e8ff`.
- Рисование на свободном фоне Screen создаёт его ребёнка в указанном месте, даже если выделен другой ребёнок. В `row` или `column` ребёнок получает `absolute yes` и локальный `pos` с осью Y вверх, не меняя поток остальных детей. Значок `Draw Rectangle` отличается от `Box`. Размер маркеров и зоны попадания задаётся в экранных точках и не меняется с zoom.
- Выделенный прямоугольник перемещается обычным перетаскиванием. Четыре угловых маркера позволяют менять его размер: противоположный угол остаётся неподвижным, при пересечении углов размеры нормализуются. Предварительная геометрия видна во время перетаскивания, отпускание записывает одну операцию undo, Escape отменяет без записи. Ограничения редактирования экземпляров, чужих файлов и осей auto-layout сохраняются.
- Проверка обеих версий охватывает разные направления рисования и изменения размера, один undo/redo, отмену, простой клик, перемещение и обычный выбор на классической диаграмме и сцене. Визуальный контур, маркеры и попадание в них проверяются в GUI.

### SCN-01 Выбор узла и части экземпляра

- Вход: щелчок на холсте сцены. Попадание ищет нарисованный узел и затем доступную рамку. Первый щелчок выбирает внешний экземпляр, двойной позволяет перейти внутрь.
- Результат: выбор указывает узел или адресуемую часть `use`. Неоднозначная часть не может быть адресована для override. Выбор не меняет текст документа.
- Escape на холсте снимает выбор без изменения текста; при правке заголовка Escape отменяет только эту правку.
- Источники: Go [sceneview_hit.go](../../go/app/sceneview_hit.go), Swift [SceneCanvasView.swift](../../Tenniarb/SceneCanvasView.swift). Проверки: [SceneCanvasEditTests.swift](../../TenniarbTests/SceneCanvasEditTests.swift). Визуальное соответствие не проверено.

### SCN-02 Добавление узла и компонента

- Вход Go: `Edit > Add` с видом узла или `Insert Component...` на холсте. При вставке компонента выбираются доступный слот или холст. Вставка в пустой элемент допустима, элемент с классическими связями не преобразуется этой операцией.
- Swift, по образцу Go, даёт `Edit > Add > Frame/Row/Text/Box`: новый `item` с телом Go пишется в конец выбранного item, use или элемента, имя свободное (`_2`). `pos` получает только ребёнок элемента, из свободного места холста; ребёнок item или use места не получает. Правка одна и составляет один undo-шаг, новый узел выбирается и показывается на холсте. Выбранная связь целью не становится (как `rowAdds` и `sceneAddTarget`): `item` пишется в элемент с `pos`, а не в блок `link`. Не портировано (11b): преобразование пустого классического элемента в сцену (`ensureSceneElement`) и запись `item` в файл маунта через окно владельца; маунт отклоняется сообщением, в том числе при прямом вызове `insertSceneItem`. Классический экран меню Add не предлагает: в mixed его пункты видимы, но disabled, в classic скрыты (10c).
- Результат: источник получает новый `item` или `use` с уникальным именем и необходимыми свойствами. Вставленный узел выбирается, изменение составляет undo-шаг. Выбор и preview компонента описаны в LIB-04.
- Источники: Go [sceneview_edit.go](../../go/app/sceneview_edit.go), [outline_scene.go](../../go/app/outline_scene.go). Swift [ComponentPickerController.swift](../../Tenniarb/controllers/ComponentPickerController.swift), [ViewController.swift](../../Tenniarb/ViewController.swift), `Document.insertSceneItem` в [Document.swift](../../Tenniarb/document/Document.swift). Проверки: [sceneedit_test.go](../../go/app/sceneedit_test.go), [SceneEditTests.swift](../../TenniarbTests/SceneEditTests.swift), [SceneDocumentTests.swift](../../TenniarbTests/SceneDocumentTests.swift). Полный паритет меню не проверен.

### SCN-03 Перемещение и изменение заголовка

- Вход: drag выбранного узла и двойной щелчок заголовка. Перетаскивание узла, у которого нет свободной позиции, перемещает ближайшего свободно позиционированного предка.
- Результат: во время drag показывается предварительная геометрия, связи следуют за концами. При отпускании записывается `pos` или override `at`. Заголовок записывается в источник либо override адресуемой части экземпляра. Отказ правки не должен оставлять промежуточную геометрию.
- Предварительная геометрия держит узел под указателем: смещение свободного узла задаётся в координатах экрана (`Placed.X/Y`), а не в трансформации gfx, которая относительна родителя. Смещение получает всё поддерево, поэтому рамка выбранного потомка идёт за перетаскиваемым предком.
- Рамка выбора служит и зоной захвата: нажатие в 5 точках вокруг свободного узла начинает перетаскивание, даже если сама фигура тоньше рамки; вне этой полосы нажатие выбирает узел под ним.
- Двойной щелчок по узлу открывает поле ввода на его заголовке: Return записывает `title` (`label` у связи) в источник одной правкой и одним undo-шагом, Escape отменяет. Узел, который пишет чужой файл, и часть экземпляра поле не открывают: такая правка пишет override `at`, и это отдельная задача.
- Перетаскивание одной связи двигает её контрольную точку: наклон виден во время drag, а не только после отпускания. `pos` связи пишется одним undo-шагом при отпускании. В сцене связь перетаскиванием не двигается: у линии нет `Placed`, поэтому нажатие на неё её не выбирает.
- Перетаскивание узла, который не свободен и лежит в потоке (`row`, `column`), меняет его место среди соседей: во время drag показывается линия вставки, при отпускании порядок пишется в текст одним undo-шагом. `pos` при этом не пишется; узел внутри `use` и узел чужого файла не переставляются.
- Источники: Go [sceneedit.go](../../go/app/sceneedit.go), [sceneview_edit.go](../../go/app/sceneview_edit.go), [build.go `MoveItem`](../../go/scene/build.go), [sceneview_pointer.go](../../go/app/sceneview_pointer.go). Swift [SceneCanvasView.swift](../../Tenniarb/SceneCanvasView.swift). Проверки: [SceneCanvasEditTests.swift](../../TenniarbTests/SceneCanvasEditTests.swift), [sceneedit_test.go](../../go/app/sceneedit_test.go), [geom_test.go](../../go/app/geom_test.go), [scene_title_test.go](../../go/app/scene_title_test.go). Перестановка потоковых детей перетаскиванием на холсте и захват узла с рамки в Swift не портированы.

### SCN-03a Создание связи

- Ctrl-drag между разными записанными item с общей родительской рамкой и общим родителем в исходнике добавляет `link` в этот родитель. Части экземпляров, пустая цель и связь узла с собой не создают правку.
- При повторяющихся именах связь содержит `source-index` и `target-index`. Запись составляет один undo-шаг; Go выбирает новую связь в модели и показывает её в Items. Выбор линии щелчком по холсту в Go не подтверждён.
- В Go Items показывает записанные связи строками `<источник> -> <цель>`, в том числе после конверсии классического элемента с `link` в сцену (5a.17): вложенная связь идёт под строкой своего родителя. Связи без имени адресуются концами: путь строки строится из них, повтор тех же концов получает `#1`, `#2` и остаётся отдельной строкой. Выбор строки выбирает связь; Delete в меню строки, а при фокусе холста Delete/Backspace удаляют её одной правкой за один undo, undo возвращает строку. Swift перечисляет связи с подписью `A - B`; путь строки и `#n` там не портированы.
- Items раскрывает родительские строки выбранной вложенной связи. Escape и выбор другого узла снимают выделение строки связи.
- Items показывает связи только у записанных владельцев. Связи определения компонента не становятся доступными для удаления через часть экземпляра.
- При восстановлении уже разрешённой связи учитывается её файл, включая совпадение смещений в разных файлах.
- Источники: Go [sceneview_pointer.go](../../go/app/sceneview_pointer.go), [nav.go](../../go/app/nav.go), [doccore_paths.go](../../go/app/doccore_paths.go), Swift [SceneCanvasView.swift](../../Tenniarb/SceneCanvasView.swift). Проверки: [scene_link_test.go](../../go/app/scene_link_test.go), [SceneCanvasEditTests.swift](../../TenniarbTests/SceneCanvasEditTests.swift).

### SCN-04 Структурные правки и владелец

- Вход Go: контекстное меню сцены `Duplicate`, `Delete`, `Move > Up`, `Move > Down`, `Move > Into Previous`, `Move > Into Next` при подходящем выборе.
- Результат: операции создают текстовую правку `.tenn`, повторно проверяют дерево и не применяют новые ошибки. Изменение составляет один undo-шаг. `Move > Into Previous/Next` не использует соседнюю связь контейнером: если сосед - `link`, операция отклоняется без изменения текста в обоих направлениях. Правку чужого смонтированного узла Swift направляет в открытое окно владельца файла; без открытого окна, для встроенной библиотеки и для классического файла отклоняет сообщением.
- Delete и Backspace удаляют выбранный записанный узел одним undo-шагом. Без выбора и для части `use` текст не меняется; Swift удаляет узел смонтированного файла через окно владельца, а без окна отклоняет. Структурные правки строки outline (элемент, дубликат, Move) и меню Items для узла чужого файла по-прежнему отклоняются: их путь в чужое окно не портирован (11b). Переименование узла смонтированного файла идёт через окно владельца, когда все правки плана остаются в одном файле; имя, на которое ссылаются разные файлы, отклоняется целиком (11b). Вставка компонента в узел смонтированного файла пишет `use` в текст этого файла через окно владельца; без окна отклоняется. Окно владельца, закрытое без сохранения, оставляет мастеру последний прочитанный текст до следующего чтения или правки (11b).
- Источники: Go `DeleteEdit`, `DuplicateEdit`, `MoveNodeEdit` в [sceneedit.go](../../go/app/sceneedit.go), [menus.go](../../go/app/menus.go), `applyFileText` в [mountdoc.go](../../go/app/mountdoc.go). Swift `Document.applySceneEdit`/`applyMountedSceneEdits` в [Document.swift](../../Tenniarb/document/Document.swift), `renameSceneNode` и `applyRename` в [ViewController.swift](../../Tenniarb/ViewController.swift), [SceneEdit.swift](../../Tenniarb/scene/SceneEdit.swift). Проверки: [scenedoc_test.go](../../go/app/scenedoc_test.go), [SceneEditTests.swift](../../TenniarbTests/SceneEditTests.swift), [SceneCanvasEditTests.swift](../../TenniarbTests/SceneCanvasEditTests.swift), [SceneDocumentTests.swift](../../TenniarbTests/SceneDocumentTests.swift). См. LIB-01.

### SCN-05 Группировка

- Вход Go: `Edit > Group` или Cmd+G для двух или более свободно позиционированных соседних узлов. `Edit > Ungroup` или Cmd+Shift+G действует на записанный item с детьми.
- Результат: структура исходного документа меняется одной отменяемой операцией. Части экземпляра и неподходящие виды узлов отклоняются.
- Источники: Go [group.go](../../go/app/group.go), [menus.go](../../go/app/menus.go). Проверки: [group_test.go](../../go/app/group_test.go). По собранным данным аналог Swift и web не найден. Полный аудит отсутствия не выполнен.

### SCN-06 Инспектор и override

- Вход: выбор узла или адресуемой части экземпляра, затем изменение свойства, параметра или варианта стиля в инспекторе. Набор строк зависит от выбранного типа и режима.
- Результат: изменение оформляется как команда свойства или override `at` в исходном тексте. Документ повторно загружается, undo возвращает прежний текст. Swift Inspector содержит секции Layout, Fill, Text, Border, Shape, Effects, Animation, Parameters и Styles.
- `+ Shadow` дописывает слой `shadow 0 -5 5`: blur 5 и чёрный цвет с альфой 1/3 - умолчания рендера, как в Go.
- Источники: Go [sceneedit.go](../../go/app/sceneedit.go), Swift [InspectorController.swift](../../Tenniarb/controllers/InspectorController.swift), [SceneEdit.swift](../../Tenniarb/scene/SceneEdit.swift). Проверки: [params_test.go](../../go/app/params_test.go), [InspectorTests.swift](../../TenniarbTests/InspectorTests.swift), [SceneEditTests.swift](../../TenniarbTests/SceneEditTests.swift). Доступность и вид контролов в окне не проверены.
- Go: с пустым выбором инспектор показывает `Title` самого элемента, а `Kind` (none/Screen/Component) - для элемента и item. `Kind` пишет, заменяет или снимает команду `kind` одной текстовой правкой и одним undo; снятие `kind` с элемента без другого сценового признака возвращает его в классическую диаграмму по 5a.17. У элемента с `--from-file` строка `Kind` видна, но попытка записи в содержимое смонтированного блока отклоняется общим guard: баннер называет причину, оба текста не меняются, ложного undo-шага нет.
- Go: выбранная связь сцены показывает строки тех свойств, которые читает `go/scene` у `link`: `Label` - `label`, `font-size` и цвет подписи `border-color`; `Line` - `color` (штрих), `line-width`, `line-style` (solid/dashed/dotted), `line-cap` (butt/round/square), `line-join` (miter/round/bevel); `Route` - `route straight|elbow` и `layout quad` одним выбором: `straight` снимает обе команды, `elbow` пишет `route elbow`, `curve` пишет `layout quad`; `corner-radius` показывается при `elbow`, умолчание рендера 12 (`elbowRadius`); выбор пишет команду целиком, поэтому слова сторон в `route elbow top` он теряет; `Display` solid/arrow рисует наконечник. `source-index` и `target-index` в инспекторе не показываются: концы задаются рисованием, а число переназначило бы связь молча. `Size` элемента и секции item (`Text`, `Border`, `Shape`, `Effects`) у связи не показываются: их команды связь не поддерживает.

### SCN-07 Текст сцены и web

- Вход Go: панель кода сцены и текстовая правка документа. Проверка отклоняет правку, которая добавляет ошибки. Swift записывает допустимые текстовые изменения через `Document.applySceneEdit`.
- Результат: исходный текст остаётся владельцем данных, обновление перестраивает сцену и создаёт undo. Web editor показывает сцену и сохраняет документ, но проверка отображения не подтверждает структурное редактирование узлов сцены.
- Источники: Go [sceneview_edit.go](../../go/app/sceneview_edit.go), Swift [Document.swift](../../Tenniarb/document/Document.swift), web [session.ts](../../web/packages/editor/src/session.ts). Проверки: [scenedoc_test.go](../../go/app/scenedoc_test.go), [SceneEditTests.swift](../../TenniarbTests/SceneEditTests.swift), [scene.test.ts](../../web/packages/editor/test/scene.test.ts).

### SCN-08 New Screen

- Вход Go: `Element > New Screen`. Пресеты: Desktop 1440 x 900, Laptop 1280 x 800, Tablet 834 x 1194, Phone 390 x 844.
- Результат: `newScreen` добавляет и выбирает item с позицией, размерами, `auto-layout column` и белой заливкой. При наличии классических связей преобразование отклоняется. Правка доступна для undo.
- Источники: `ScreenSizes`, `newScreen`, `ensureSceneElement` в [sceneview_edit.go](../../go/app/sceneview_edit.go), меню в [menus.go](../../go/app/menus.go). Проверка: [scene_gui_test.go](../../go/app/scene_gui_test.go).

### SCN-09 Code и диагностика

- Собственный текст узла показывает дочерние поддеревья заглушками. При применении заглушки восстанавливают исходные поддеревья, даже если их удалили или переименовали в панели. Одноимённые дети сопоставляются по порядку; полностью записанный новый узел сохраняется как введён. Отступы табуляцией и символы Unicode сохраняются.
- Вход Go: `View > Toggle Code`, Cmd+Shift+Y. Панель показывает собственный текст выбранного узла. Код части экземпляра доступен только для чтения, её свойства меняют через инспектор.
- Результат: корректный текст применяется к владельцу через `sceneEdit`. Синтаксически неверный текст не применяется. Пустая панель не удаляет скрытое поддерево. Правка доступна для undo.
- Go и Swift: команда документа (`item`, ...), набранная в панели свойств классического item, применяется, когда панель теряет фокус, target меняется, документ сохраняется или решается вопрос о несохранённых изменениях; item попадает в дерево Items, элемент читается как сцена по 5a.17, правка - один undo; пока панель в фокусе и ничего из этого не происходит, черновик не применяется. Конверсия не дописывает классические `corner-radius`, `border-color` или `padding`: после неё действуют умолчания сцены, поэтому размер и прямые углы меняются по решению 5a.17.
- Swift: панель кода сцены и панель свойств классики держат черновик, пока target тот же, панель в фокусе и модель показывает тот же текст; ответ модели не заменяет текст. Отложенная правка проверяет identity обоих target после паузы и не применяет текст к новому выбору. Валидная команда документа при смене target сначала применяется старому владельцу, затем панель получает новые target даже при конверсии в сцену, чтобы undo возвращал панель активному item. При возврате в классику scene Code синхронно заменяется свойствами этого item; программный echo модели не создаёт отложенную правку, а dirty-check внутри уведомления модели не применяет панель повторно и не очищает redo. Невалидная команда документа не применяется и не перезаписывается при смене target: старые target и текст остаются в панели, а `isDocumentEdited` и `hasUnautosavedChanges` синхронно возвращают true, поэтому автоматическое закрытие и recovery не считают документ чистым. После валидного flush оба getter сразу сравнивают текущий текст с сохранённой базой, не ожидая асинхронный `store.modified`. Смена target, undo/redo и внешняя правка (агент) с другим значением модели перечитывают панель. Правка уходит владельцу после паузы 0.35 и 0.3 с; потеря фокуса не отменяет отложенную правку, если target/selection не сменились.
- Для исправимой диагностики баннер показывает кнопку `Fix`. Она заключает нужные заголовки в кавычки одной правкой. Кнопка `Fix All` в исходниках не найдена.
- Источники: [menus.go](../../go/app/menus.go), `applySceneCode` в [inspector_scene_code.go](../../go/app/inspector_scene_code.go), `fixDiagnostics` в [diagnosticfix.go](../../go/app/diagnosticfix.go). Проверки: [props_gui_test.go](../../go/app/props_gui_test.go), [bannerfix_gui_test.go](../../go/app/bannerfix_gui_test.go). См. ENG-04 и SCN-06.

### SCN-10 Предложения по улучшению

- Вход Go: `Element > Suggest Improvements...`, Cmd+Alt+U, для открытой сцены. `Preview` показывает изменение, `Apply` применяет предложение. Для результата только с отчётом кнопок применения нет.
- Результат: применение создаёт один undo-шаг в файле владельца. Устаревшая версия и новые ошибки отклоняются. После применения список обновляется.
- Источники: `showSuggest`, `suggestionEdits`, `applySuggestion` в [suggest.go](../../go/app/suggest.go). Проверка: [suggest_gui_test.go](../../go/app/suggest_gui_test.go).

### SCN-11 Воспроизведение анимации

- Вход Go: `View > Play Animations` или переключатель `Play` в секции Animation инспектора выбранного анимированного item. Ползунок показывает кадр от 0 до 100.
- Результат: переключатель запускает или останавливает воспроизведение. Перемещение ползунка останавливает его и показывает выбранную долю длительности. Эти действия не меняют исходный документ.
- Источники: `toggleAnimations`, `animScrub` в [sceneanim.go](../../go/app/sceneanim.go), `sceneAnimation` в [inspector_scene.go](../../go/app/inspector_scene.go). Проверки: [sceneanim_test.go](../../go/app/sceneanim_test.go), [sceneanim_panel_gui_test.go](../../go/app/sceneanim_panel_gui_test.go). См. ENG-07.
