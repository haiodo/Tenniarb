#  Changelog

## Unreleased

* Go и Swift: угловой маркер темнеет при наведении и показывает диагональный курсор изменения размера.

* Swift: автосохранение раскрытых строк дерева включается после назначения источника и восстанавливает элементы по пути. Локальная сборка Xcode выбирает нативную архитектуру.

* Go и Swift: размер выбранного блока меняется серыми угловыми маркерами с постоянной экранной геометрией.
* Go и Swift: Tab в дереве создаёт item в выбранном элементе; следующий связанный item учитывает актуальное положение и размер источника, а камера показывает новый блок.
* Swift: палитра инспектора поддерживает готовые и недавние цвета, hex, сброс и системный выбор цвета с undo. Тулбар приближен к Go, линии между карточками скрыты.
* Swift: короткое быстрое перетаскивание прямоугольника учитывается по расстоянию, без задержки на удержание. Палитра закрывается без отложенной анимации.
* Swift: начальная раскладка sidebar не создаёт конфликтов ограничений при нулевой ширине окна.

* Go: расширена GUI-проверка рисования, связей, перемещения, изменения размера и undo на непустой диаграмме при увеличении.
* Swift: сгруппированы команды тулбара, исправлены Fit и Code в сцене, иконки дерева и высота Items; размеры показываются подсказками, холст учитывает тёмную тему.

* Go и Swift: команды создания и масштаба сгруппированы в тулбаре; Draw Rectangle показывает понятную иконку и сохраняет активный режим после одиночного клика.

* Go и Swift: маркеры изменения размера вынесены за рамку; их размер, зона захвата и стиль выделения сохраняются при масштабировании.

* Go и Swift: угловые маркеры меняют размер вложенных элементов в `row` и `column`. При перетаскивании видны новые размеры фигуры и положение соседей. Документ меняется при отпускании кнопки мыши.
* Go и Swift: Draw Rectangle создаёт прямоугольник протягиванием, а угловые маркеры меняют размер выбранного блока одним undo-шагом.

* Go и Swift: команды создания вынесены иконками в верхний тулбар. Go уменьшает часть внешних отступов карточек до 4 pt и удаляет дополнительные trailing spacers тулбара. Swift сохраняет последующие правки сцены после преобразования классической диаграммы.
* Go: иконки панелей и тулбара приведены к единому плоскому стилю без стеклянных кнопок; Goto Item открывает popover на всех платформах, Reset Zoom показывает иконку лупы вместо текстовой капсулы `100%`.
* Go: двойной щелчок по узлу сцены открывает поле на его заголовке; Return пишет `title` одной правкой и одним undo-шагом.
* Go: панель Items берёт строки из дерева элемента и для классической диаграммы; строка выбирает и узел, и сам item, перестановка строк перетаскиванием работает и в классике.
* Go: инспектор связи сцены показывает все свойства, которые читает `go/scene` у `link`: `line-cap`, `line-join`, выбор `route`/`layout quad`, `corner-radius` при elbow, кегль и цвет подписи; `source-index`/`target-index` не показываются.
* Демонстрации: сценарий шагов, драйвер и библиотека компонентов в `demos/`, один сценарий идёт на Linux, macOS и Windows (спека `demos.md`); `make demo` пишет видео и кадр на шаг, `make demo-ci` гоняет короткий сценарий на Linux в контейнере без записи.

* Go: рисунок сцены выбирается на каждый `item` по вложенности (спека 5g): лист без детей рисуется по классике (радиус 8, паддинг 4, кегль 18), контейнер с детьми - по дизайну (паддинг 10/6, кегль 18, радиус 0); рамка без `border-color` у любого `item` вне раскладки серая `#424242`, поэтому только что созданный `item` видно на холсте; числа стали базовыми наборами свойств `leaf` и `container`, которые `styles { leaf { … } }` и `styles { container { … } }` перекрывают по имени; а непонятое значение свойства в сцене теперь warning, не error; базовый набор получает только `item` верхнего уровня: у вложенного нет ни базового радиуса, ни рамки, ни паддинга, кегль и цвет приходят наследованием, а метрика строки листа остаётся классической (текст выше на 2 pt, спека `item-model.md`, «Риски»).

* Go: компонент, брошенный на холсте, становится ребёнком ближайшего `item` под указателем, а `pos` считается в его координатах (правило LIB-04 в `engine.md`); мимо любого `item` компонент встаёт свободно на элементе, на связь и на пустое место - никуда.
* Go: строки сцены в Items переставляются перетаскиванием (на строку - последним ребёнком, на верхнюю или нижнюю кромку - перед или после соседа), а на холсте узел `row`/`column` меняется местами с соседями по линии вставки; строка под курсором показывает placeholder места вставки. Предварительная геометрия держится под указателем, выделенный узел тянется с рамки (5 точек вокруг), и рамка выбранного потомка идёт за перетаскиваемым предком.

* Go: рабочее окно переведено на gowt 0.17.0 и стиль Rex: холст, инспектор и Code получили отдельные рамки и палитру светлой/тёмной темы, левый toolbar складывает plain-иконки в More при resize, панели непрозрачные, инспектор меняет ширину без сброса при refresh, выравнивается с холстом по верхнему краю и остаётся с одной рамкой карточки без отдельного separator и native edge line, верхние полосы центра и инспектора таскают окно через `DragsWindow`, имя документа перенесено в верхнюю полосу холста без native дубля и сохраняет экранную позицию при Hide/Show sidebar, настройка стеклянных панелей удалена, а правые группы toolbar в content и inspector получили дополнительный отступ справа.
* Go, Swift и Web: новый документ открывается пустой классической диаграммой `element "Unnamed diagram" { }`. Явный `kind Screen` сохраняет scene profile и scene-специфичный Tab. New Element (дочерний), New item и Add > Frame не меняются.
* Go, Swift и Web: Tab на classic canvas при выбранном item добавляет `Untitled N` и исходящую Link от прежнего выбранного, выбирает новый item и объединяет item с Link в один undo; повторный Tab продолжает цепочку, Option+Tab копирует свойства, при пустом выборе добавляется свободный item без Link, стили существующих items не меняются. В Outline Go и Web по-прежнему добавляют top-level item без Link.
* Swift: PNG выбранного поддерева сцены берёт нарисованные границы, как Go: экранная тень, собственный clip узла и клипы, поворот предков, связи с cap/join и arrow внутри поддерева входят, пересекающий сосед область не расширяет; кадр рисуется от корня экрана, связь - в полном мире цепочки с clip и opacity предков, порядок связей как `screen.links`, пунктир не переходит на следующую связь.
* Swift: Edit > Add в сцене по образцу Go даёт Frame, Row, Text и Box: `item` ребёнком выбранного item, use или элемента, `pos` только у ребёнка элемента, одна правка - один Undo; маунт отклоняется сообщением (11b); классический экран меню не предлагает: в mixed пункты видимы, но disabled, в classic скрыты (10c).
* Swift: Code-панель сцены и панель свойств классики держат черновик, пока target тот же, панель в фокусе и модель показывает тот же текст: ответ модели не заменяет текст, курсор не прыгает; смена target, undo/redo и внешняя правка (агент) с другим значением модели перечитывают панель; потеря фокуса не отменяет отложенную правку, если target/selection не сменились.
* Swift: новый документ и конверсия классической панели свойств в сцену сохраняют корректный target и один undo/redo; невалидный document draft не перезаписывается сменой target и удерживает dirty при закрытии, отложенная правка не попадает в другой item, а сохранение конверсии синхронизирует dirty обоих профилей с записанным текстом.
* Swift: dirty обычной открытой сцены сохраняет `store.modified`, а scene-профиль по `kind` учитывает только собственную явную команду, не resolved/default `type`; текст без явного kind сохраняет классические метрики Go.
* Swift: инспектор элемента без выбора показывает `Title` и `Kind`, а инспектор item - `Kind` (none/Screen/Component) с записью, заменой или снятием команды одним undo.
* Web: `isSceneElement` распознаёт сценовые kind в элементе и блоке item по правилу 5a.17.
* Go: gowt обновлён до 0.16.2 с частичной перерисовкой Direct-холста на macOS.
* Go: связи классической диаграммы выбираются по нарисованной линии и подсвечиваются.
* Go: Ctrl-перетаскивание на macOS рисует связь вместо открытия контекстного меню.
* Go: исправлено падение на macOS при открытии редактора тела карточки через Shift+Enter.
* Swift: панель Code редактирует исходник выбранного узла сцены, сохраняет скрытые поддеревья и поддерживает Undo.
* Swift: диагностика загрузки сцены отсортирована и не повторяется. Повторный экспорт сообщает исходную ошибку построения.
* Swift: Ctrl-перетаскивание соединяет соседние узлы сцены и выбирает новую связь в Items.
* Swift: Delete и Backspace удаляют выбранный узел сцены, Escape снимает выделение.
* Swift: экспорт SVG сохраняет CSS-анимации сцен.
* Swift: экспорт страниц в PNG и PDF включает выбранный элемент и его потомков.
* Swift: отчёт экспорта страниц как в Go: молчит при полном успехе, называет пропущенные страницы одной строкой, показывает бокс при нуле записанных страниц или ошибке записи файла.
* Swift: кнопка + Shadow в инспекторе пишет слой shadow 0 -5 5, как Go; цвет и размытие остаются умолчаниями.
* Swift: сравнение с Git работает и для классической диаграммы: отчёт, выбор строки и `Revert to HEAD` одной операцией модели с сохранением undo-истории, камеры и выбора.
* Swift: Back, Forward и Show on Canvas возвращают цель на экран: камера сцены центрирует узел вне вида, классика - item, который не помещается целиком, строка элемента раскрывает свёрнутых родителей и прокручивается в outline; зум не меняется.
* Swift: контекстное меню Items: классический item - Duplicate, Delete и Copy Link; компонент - Insert; сценовый узел - Move, Zoom to Item, Delete, Go to Component и Copy Link; панель перечисляет items и links классической диаграммы, выбор синхронизирован с холстом, Return переименовывает item.
* Swift: ссылка на корень файла и на часть экземпляра (`use/part`) открывает нужную копию `use` и её узел; Copy Link с холста и из Items пишет тот же путь, комментарии адресуют части экземпляров.
* Swift: внешняя правка файла у изменённого документа спрашивает, сбросить ли правки, как Go; конфликт не даёт autosave писать, ручной Save спрашивает перед перезаписью, `File > Reload` (Cmd+R) перечитывает файл; Goto Item переехал на Cmd+F, как в Go.
* Swift: смешанный `.tenn` показывает классический и сценовый элементы каждый своим профилем: классика получает значения своего модельного элемента по нарисованному узлу (повтор имени, точка в имени), значения items маунта и элементов смонтированного файла, как в Go, не подставляются; outline, Open Link и Back/Forward находят оба, Open Link раскрывает свёрнутую строку; удаление классического item на холсте убирает и называющие его связи одним Undo, сценовый item удаляется один.
* Swift: структурные правки outline смешанного и сценового документа пишут текст: новый элемент с нумерацией Go, переименование строки и из меню со ссылками, удаление с детьми, дубликат в конец родителя с тем же именем и Move Up/Down элемента - каждый одним Undo; после добавления, дубликата и их redo строка выбрана, Undo добавления не оставляет выбор на исчезнувшем пути, Move, его Undo и redo держат выбор на перемещённом элементе по его пути. Cmd+D дублирует элемент при фокусе в дереве, контекстное меню outline - строку под курсором (клон модели у классики, текст у сцены), правый клик по пустому месту снимает выбор; с фокуса холста Go дублирует сценовый узел, в Swift этот путь не портирован. Родитель и узел смонтированного файла отклоняются сообщением. Cut/paste/drag строк и Move Into из строки остаются выключены.
* Swift: правка узла смонтированной библиотеки из окна мастера идёт в открытое окно владельца: один Undo у владельца, мастер читает тот же текст, Undo владельца возвращает оба окна, сохранение библиотеки пишет её файл и не меняет `--from-file` мастера; удаление с холста, вставка компонента в узел маунта и переименование в пределах одного файла идут туда же, перечитанная извне библиотека отдаёт мастеру новый текст, сравнение видит правку строкой и возвращает её через окно владельца. Встроенная библиотека остаётся только для чтения; структурные правки строки outline, `Move`/`Delete` меню Items чужого узла и переименование со ссылками в разных файлах отклоняются.
* Go: `Edit > Add` при выбранной связи сцены пишет `item` в элемент с `pos`, а не в блок `link`; `Move > Into Previous/Next` отклоняется, если сосед - связь.
* Go: `Cmd+S`, `Save As` и вопрос о несохранённых изменениях применяют валидный `item` из панели свойств классики до записи и до `isDirty`.
* Go: инспектор выбранной связи сцены показывает `Label`, `Position`, `Color`, `Width`, `Style` и `Display`, без `Size` элемента и секций item.
* Go: `item`, набранный в панели свойств классики, добавляется в дерево и переводит элемент в сцену без материализации классических радиуса, рамки и отступов: после конверсии действуют умолчания сцены.
* Go: после конверсии классического элемента с `link` в сцену связи остаются в Items строками `A -> B`: строка выбирает связь, повтор концов получает `#1` и остаётся отдельной строкой, Delete удаляет связь одной правкой и одним undo, undo возвращает строку.
* Go: инспектор элемента сцены без выбора показывает `Title`, а у элемента и item - `Kind` (none/Screen/Component): команда пишется, заменяется или снимается одной правкой и одним undo. У элемента с `--from-file` отказанная правка `Kind` показывает причину в баннере и не меняет тексты или undo-историю.
* Go: компонент, брошенный на холст, встаёт внутрь item под указателем с `pos` в координатах этого item, а не рядом с корнем элемента.

## Version 2.4.0

* Swift: сценовый холст двигается колесом (Shift - боком, Command - вокруг курсора) и пинчем, а Zoom
  In/Out/Reset из меню и панели правят его камеру; изменение размера окна её больше не сбрасывает.

* Перетаскивание компонента из панели Items на холст работает и в Linux, и в Windows: текст переноса
  начинался с NUL, а перенос текста обрезает строку на первом NUL.

* The UI SDK wireframe kit groups its 256 parts under seven category elements - `Actions` (19), `Forms` (88),
  `Display` (58), `Overlays` (37), `Navigation` (33), `Feedback` (6), `Media` (15). A category carries no
  `kind` and no parameters, so the component browser lists the parts by group and a use names the category:
  `use ui.Forms.Select`. The generated markup of `examples/ui-sdk.tenn` is unchanged.

* Swift: the scene engine starts in `Tenniarb/scene` with the file tree and its `--from-file` mounts
  (paths relative to the mounting file), `export let` parameters, styles, kinds, and row/column
  auto-layout with gap, padding, align, justify and fill/hug sizes; text items take the size of their
  title and an expanded element comes out placed. Rows of the port live in `docs/swift-parity-map.md`.

* Swift-приложение открывает сценовый документ как сцену и рисует первый элемент сценовым движком:
  заливка и градиент, рамка и скругление, тени, прозрачность и поворот, строки заголовка и тело,
  картинки файлов и связи со стрелкой. Клик выбирает нарисованный item (синяя рамка): внутри `use`
  он берёт экземпляр целиком, двойной клик входит на уровень глубже, и ещё двойной клик правит `title`
  в нативном поле поверх коробки item. Return и уход фокуса применяют правку через документ одним
  undo-шагом, Escape отменяет. У написанного узла правится его строка, у части компонента - `at`-override
  в `use` вокруг неё, так что другие копии и файл библиотеки не меняются; часть без однозначного имени
  холст отвергает с сообщением. Узел, показанный из смонтированного файла как есть, отвергается с
  «`файл` is a mounted file: open it to edit it». Outline сценового документа перечисляет элементы
  файла (вложенные как в файле, маунт - одна строка), и строка показывает свой элемент на холсте.
  Панель Items под outline перечисляет нарисованные items показанного элемента, раскрывает вложенные и
  выбирает item на холсте по строке. File > Add Library… подключает файл компонентов: в конец документа
  пишется `element "lib" --from-file "lib.tenn"` (имя свободное, путь от папки документа, файл вне
  воркспейса отвергается), и строка маунта сразу появляется в outline. File > Insert Component… открывает
  лист со списком компонентов библиотек и узлов, которые документ уже использует: заголовки групп, поиск
  по имени, Return/двойной клик вставляет. `use <path> as <имя>` пишется в выбранный item, в слот
  экземпляра (меню слотов) или на холст со свободным `pos`, имя свободное, undo один. Превью компонента и
  перетаскивание из панели Items не портированы. File > Selection as PNG… (⇧⌘E) и Selection as PNG at
  Scale 1x/2x/3x пишут выбранный item на прозрачном фоне (без выбора - весь экран); File > Export Pages
  as PNG…/PDF… пишет страницу на элемент, `01-Name.png` или многостраничный PDF. Границы выделения -
  рамка item без обводки и теней, и рисуется только поддерево выбора, а не весь экран, как в Go.

* Swift открывает и сохраняет JSON Canvas (`.canvas`): файл читается в текст `.tenn` (группы, позиции
  с отрицанием y, тексты, картинки, ссылки, шесть цветов Obsidian) и идёт обычным путём документа, а
  сохранение в `.canvas` конвертирует текущий текст обратно. Что формат не может удержать, остаётся в
  заметках конверсии; текст импорта совпадает с `canvas2tenn` байт-в-байт, JSON экспорта структурно
  равен `tenn2canvas` на общих фикстурах.

* Item с `path` рисует векторную иконку вместо рамки: `view-box` вписывается в размер item, цвет,
  `border-color` и `line-width` можно задать на путь, `fill-rule` учитывается; без `view-box` лист
  берёт размер пути. Парсер понимает M/L/H/V/C/S/Q/T/A/Z, относительные и повторные команды и дуги.

* Панель Items получила режим Components: компоненты смонтированных библиотек и свои узлы документа,
  заголовки групп, подсказка при пустом списке и превью выбранного компонента. Строку можно вставить
  двойным кликом или Return (через выбор/slot, как Insert Component) либо перетащить на холст - тогда
  `use` пишется с `pos` точки сброса. Картинок в строках и drag из превью пока нет.

* Холст проигрывает анимации сцены: rotate, scale и opacity каждые 16 мс в цикле, как редактор Go.
  В инспекторе у выбранного item с анимацией есть заголовок (`spin, 1.2s linear`), переключатель Play и
  перемотка Frame 0..100. Цвета и `pos` на холсте не играют, как и в Go; поворот идёт вокруг центра
  рамки, а не центра чернил.

* Поле правки заголовка на холсте больше не просвечивает текстом item'а: непрозрачная заливка, серая
  рамка и скругление по `corner-radius`, строка по центру высоты бокса - как inline-редактор Go.

* Инспектор приведён к виду Go: складные секции с треугольником, колонка подписей 68 pt, пары
  X/Y и Grid в одной строке, сегменты Fixed/Hug/Fill рядом с полем размера, свотч цвета 24x24
  и компактные строки. Панель цвета - системная, не поповер gowt.

* Инспектор начинается сверху: контент правой колонки больше не прижимается к нижнему краю, когда
  строк меньше высоты панели.

* Комментарии работают и на классической диаграмме: пины встают по имени item'а (detached - у начала
  элемента), правый клик и режим C ставят комментарий, клик по пину открывает тред. Конвенция точек
  повторяет Go: у узла y-down от бокса, без узла - y-up от начала элемента.

* Классический инспектор получил секции Item defaults и Link defaults: значения по умолчанию для item'ов
  и связей элемента (`styles { item }` / `styles { line }`) правятся одной операцией модели с undo.
  Сегменты размера и мультивыбор ещё не портированы.

* Окно держит до четырёх собранных экранов вне холста: возврат к элементу не пересобирает сцену, пока
  документ не изменился. Пятый экран вытесняет самый старый, правка сбрасывает кэш.

* В режиме Compare with Git правый клик по строке даёт Revert to HEAD: узел возвращается к версии из
  репозитория одной правкой с одним undo, отчёт пересчитывается.

* Битое выражение `${...}` в сцене теперь видно при загрузке: файл, строка и колонка выражения идут в
  диагностику, загрузка продолжается. Текст ошибки у JavaScriptCore свой, позиция совпадает с Go.
  Баннер на холсте эту диагностику не показывает, пока сцена собирается.

* Правый клик по сцене или классической диаграмме даёт Copy Link: ссылка `tenniarb://` называет текущий
  элемент и выбранный узел (или item) и кладётся в буфер обмена, а примечание объясняет, где она
  работает. Для несохранённого файла — «Save the file to copy a link to it.».

* File > Import Pen File… выбирает один или несколько `.pen`, конвертирует их в фоне и кладёт `.tenn` рядом
  с первым файлом, затем открывает результат; пропущенные фичи показываются заметками импорта. Sidecar-файлы
  и пиксельная сверка с gfx/pen ещё не портированы.

* Связи на холсте идут за перетаскиваемым узлом ещё до отпускания мыши: рамка узла двигается вместе с
  ним, поэтому пересчёт линий на каждой перерисовке видит новое место. Отвергнутая правка возвращает
  и узел, и линию.

* Портирован движок импорта `.pen`: файл pen.dev превращается в `.tenn` с авто-layout, компонентами,
  слотами, переменными темы и иконками-путями; вывод совпал с Go байт-в-байт на всех фикстурах и грузится
  движком сцены. Пункт File > Import Pen File…, запись рядом с исходником и отчёт об импорте ещё не портированы.

* Navigate > Back (⌘[) и Forward (⌘]) ходят по местам, где вы были: элемент, выбранный узел или item
  классической диаграммы. Записи хранят имена, поэтому переживают правки и переименования; неразрешимая
  запись пропускается. Кнопок в шапке панели Code и прокрутки к месту пока нет.

* Комментарии, написанные другой программой (сервисом или агентом), появляются в окне без перезагрузки:
  раз в секунду проверяется файл комментариев, пины и открытый тред обновляются, а недописанный ответ
  сохраняется. Комментарии смонтированных библиотек пока не показываются.

* Element > Rename (⌘⇧R) и Rename в контекстном меню outline переименовывают узел сцены или элемент:
  если на имя ссылаются, вопрос Yes/No/Cancel решает, идти ли ссылкам следом, и имя со всеми ссылками
  ложится одной правкой с одним undo. Занятое имя, пустое имя и ссылка в смонтированном файле
  отвергаются сообщением. Двойной клик по строке Items и правка ссылок в библиотеках ещё не портированы.

* Движок ссылок сцены: `References` находит пути `use`, `at`/`replace` и концы связей, а `RenamePlan`
  собирает правки нового имени и всех ссылок с проверкой занятого ключа. UI переименования и один undo
  поверх него ещё не портированы.

* View > Compare with Git (⌘⌥G) сравнивает сцену с версией `HEAD`: outline показывает добавленные,
  удалённые, изменённые и перемещённые узлы цветом, холст обводит изменённые, строка выбирает узел.
  Возврат узла к HEAD и сравнение классических диаграмм ещё не портированы.

* Встроенные библиотеки едут в бандле (`Contents/Resources/libraries`), а `--from-file "tenniarb-library://name"`
  (или `owner/name`) находит их по порядку Go: `<config>/libraries`, `TENNIARB_LIBRARIES`, папка программы,
  ресурсы `.app`, `libraries` вверх от воркспейса. Установленная копия перекрывает встроенную; UI установки
  и открытие такой библиотеки своим окном ещё не портированы.

* View > Comments… (⇧⌘M) показывает список тредов документа, переход открывает элемент, выбирает узел
  и тред; View > Show Resolved Comments показывает и resolved-пины. Пины классики и опрос сервиса ещё
  не портированы.

* File > Open Link… (⇧⌘O) открывает `tenniarb://`-ссылку или простую форму `path#Element/node`: файл
  находится по домашней папке, репозиториям открытых документов или папке активного файла, затем окно
  переходит к элементу и узлу. Схема `tenniarb` зарегистрирована в Info.plist и принимается приложением.
  Copy Link, список ссылок и предложение клонировать репозиторий ещё не портированы.

* Режим комментариев на холсте: `C` включает перекрестие и сообщение, клик ставит комментарий в точку
  или узел, `Esc` выходит; выбор и перетаскивание в режиме не срабатывают, смена элемента режим снимает.
  Пункта меню для режима пока нет.

* Классический инспектор получил редактор body (markdown с отложенной записью и undo), секцию
  Effects с пресетом тени и списком слоёв, а при пустом выборе - read-only Styles. Item/Link defaults и
  мультивыбор ещё не портированы; многослойная тень рисуется только последним слоем (ограничение
  классического рисовальщика).

* Портированы ссылки `tenniarb://`: построение и разбор URL и простой формы `path#Element/node`,
  нормализация git remote, `Of`/`Resolve` по клонам и `DocKey` (`repo:<remote>#<rel>` или `path:<abs>`).
  Комментарии получают ключ через `CommentsController(url:)` и `DocKey`, так что файл комментариев общий
  с Go-сервисом; открытие ссылок и регистрация схемы не портированы.

* Комментарии вышли на холст: пины открытых тредов показывают место узла или точку элемента, клик
  открывает тред с ответом, Resolve/Reopen и Delete, а правый клик «Add Comment…» ставит новый якорь.
  Режим комментариев, список и переходы к комментарию, пины классики и общий с Go-сервисом ключ документа
  ещё не портированы.

* Смонтированную библиотеку можно открыть своим окном: File > Open Library показывает библиотеки текущей
  доски (alias — file), а доска перечитывается, когда файл библиотеки изменился из этого окна. Правка
  узла библиотеки прямо из окна доски, несохранённые черновики библиотек и открытие на месте ещё не
  портированы.

* Портирована модель комментариев: тред с якорем (элемент, путь узла, точка), ответы, resolved/open,
  ограничение 10000 символов и хранение по документу в `<config>/comments/` атомарной записью. UI пинов и
  тредов пока нет, ключ документа передаётся снаружи.

* Инспектор показывает и классическую диаграмму: у выбранного item или связи - имя, заголовок, позиция,
  размер, заливка, текст, рамка, форма и секция Line для связи, без выбора - элемент с именем и Grid.
  Правка идёт операцией модели с undo; тело, тени, умолчания item/link и стили ещё не портированы.

* Шаблоны компонентов портированы в движок сцены: `template` читается из блока, `%{...%}` или строки,
  `${name}` подставляет параметр, `<slot/>` и `<slot name/>` - содержимое `use`, а `Render`/`RenderElement`
  собирают текст компонента с пределом вложенности 64. Вызовов в приложении пока нет, это движок.

* File > Export SVG… сохраняет показанный элемент сцены в `.svg`: заливка и градиент, рамка с пунктиром,
  тень, прозрачность и поворот, заголовок и тело с run'ами, картинки base64, иконки-пути и связи с
  наконечником. Анимации не пишутся (кадр статичный), тени и иконки приближены, размер корня - по
  `screen.w/h`, а не по выступающей обводке, как в Go.

* Правый клик по item на сцене даёт «Export text as html»: заголовок и тело выделенного item уходят в
  буфер обмена готовым HTML - жирный, курсив, код, цвет, размер и ссылки сохраняются. Разметка совпадает
  с Go байт-в-байт, включая экранирование.

* Меню Element получило Move Up/Down/Left/Right (⌘⌥ стрелки): узел сцены меняется с соседом или уходит
  внутрь соседа одной правкой и одним undo, узел остаётся выбранным, у flow-родителя `pos` снимается.
  Узел смонтированного файла отвергается, как и остальные правки сцены.

* Приложение теперь само создаёт `AppDelegate`: до этого системный делегат был nil, и опрос внешних
  изменений, восстановление после остановки, меню Open Library и приём URL-схемы не работали в живом окне.

* Несохранённые документы переживают остановку приложения: по `SIGTERM`/`SIGINT` они пишутся в
  `~/Library/Application Support/Tenniarb/recovery/<дата-время>/` с манифестом, а следующий запуск
  предлагает открыть их как черновики (один undo назад к файлу). Несохранённые правки смонтированных
  библиотек пока не сохраняются.

* Swift подхватывает файл, изменённый другой программой: раз в 500 мс открытые документы сверяют
  время изменения и размер, неотредактированный документ перечитывается (включая `.canvas`), а
  отредактированный сохраняет свой текст. Выбор в outline после перезагрузки не сохраняется.

* Тело item рисует оглавление по `toc`: заголовки до заданной глубины (1..6, по умолчанию 3) встают
  перед текстом, размер шрифта тела минус 2, отступ на уровень. У заголовков появились якоря
  (`-2`, `-3` для повторов), и явная ссылка `[текст](file#якорь)` проверяется по ним с сообщением как
  у Go.

* Swift показывает структурный инспектор сцены правой колонкой: выбранный item, экземпляр или часть
  компонента и его свойства - layout, заливка, текст, рамка, форма, прозрачность и скрытость. Поле
  держит собственное свойство узла, значение в эффекте показано подсказкой; правка идёт одним undo,
  часть экземпляра пишется `at`-override в `use`. Секция Parameters показывает `export let` компонента:
  стилевую группу - списком или чекбоксами, остальное - полем; секция Styles - группы ближайшего
  `styles`-блока, выбор заменяет член группы на месте, у части пишется разница в `at`. Effects даёт
  пресет тени (`soft`, `floating`, `custom`) и список слоёв с правкой XY, размытия и цвета; строки
  размера получили сегменты Fixed/Hug/Fill. Анимация и переход к компоненту ещё не портированы.
  Выбранный item перетаскивается: нажатие на него пишет
  новый `pos` на отпускании, у части - `at`-override, а item внутри auto-layout двигает свой контейнер.
  Камера - только fit и прокрутка; зума, изменения размера, правки тела и библиотечного окна нет;
  сохранение пишет текущий текст документа.

* `.tenn` is read with `github.com/haiodo/tenn` in both versions: the Swift app takes the parser as a
  package instead of its embedded copy, on v1.0.3 where the lexer, the token, `SlowLexer` and the
  diagnostics are public; Go stays on v1.0.1, where empty literals survive the parse.

* Swift saves a position to a hundredth of a point like Go and web do, so the shared golden
  `web/fixtures/Example.saved.tenn` stops carrying the float32 noise as `-592.5537109375`.

* `tenniarb generate FILE ELEMENT` prints a screen as code from the `template` of its parts: every `use`
  below the element prints the template of its component with the values of its block and the content of
  its slots nested in, and the element's own template, or `-template`, wraps the result. `libraries/ui-sdk.tenn`
  writes those snippets for the ui-sdk parts, `examples/ui-sdk.tenn` composes them into a settings page.

* Go to Component finds the library a document mounts in its own folder: the path of a mount was resolved
  from the workspace root, so the design under `examples/` answered "which this document does not mount"
  for every component. A mount above the open document, of a screen opened with `entry "../Design.tenn"`,
  opens the file that writes it in the current window, with the component selected there.

* Dragging a component row of the Items browser onto the canvas works with the mouse again: a click on
  the row ran the canvas's own selection with the use path, found no node and deselected the row, so the
  drag never started. The row menu of a component is Insert, as a double click does, not the canvas
  node's Add/Duplicate/Delete, and a group heading has no menu or Copy Link.

* Insert Component lists the nodes the document itself reuses, by a path from the root, next to the
  components of its libraries: a file that keeps its design system inline (tenniarb.tenn) now has
  something to insert instead of "the document mounts no library". The Items browser shows them too,
  and a drop writes the use. A node no `use` names is not listed.

* Insert Component and the Items browser group the list by the branch a component is defined in
  (`Icons`, `Chrome`, `Code` in tenniarb.tenn), with a heading row where the branch changes. A preview
  is drawn at the screen density on one canvas size for every row: the tree draws each picture into the
  bounds of the first one, so a wide component came out stretched and every preview was soft on a
  Retina screen. A small component is blown up to four times in the picker's preview pane.

* `libraries/native.tenn`: one native desktop library for macOS, Windows 11 and Linux, light and dark.
  A theme item holds what the three systems share and a system item only what it changes, so `Theme`
  takes `osName` and `theme` over two `--from-item` lines and there is no per-platform copy of the file;
  the components read `ctx.*`, and `Skins` in the demo shows all six variants of one screen.

* `context --from-item <path>` reads the properties of an item as context keys: a theme or any
  palette is data, and the path is a value, so `context --from-item ${theme + '.' + osName}` picks the
  item by parameters. A path that names nothing is an error where the context is written.

* `check` and `validate` compile every `${...}` with the same JS engine that runs it and report a
  broken one at the file, line and column: a file with `${1 + }` used to pass and leave `render` with
  "the element has nothing to draw". That message now lists the warnings that kept the element empty.

* The design skill keeps `SKILL.md` under 2000 words: the tool notes moved to `tools.md`, the limits and
  `context` to `format.md`, the short recipes to `layout.md`. The MCP server instructions are 555
  characters.

* The canvas draws the scene in gowt's Direct mode: the visible part in one pass per frame at
  exactly zoom×dpr, so a shadow keeps its size at every zoom and a camera move shows its own frame,
  not scaled tiles of the old one. A very large classic diagram costs more per frame than tiles did.

* A classic diagram of a few megabytes opens again: the code pane read the whole text once per
  highlighted span, so 235k spans of 7 MB never finished; above 64 KB it draws the text plain.

* A pair of inspector fields, Position and Size, names its values beside the fields: a letter inside
  a field counts into its width on Linux, and two such fields ran past the panel edge.

* The `+` of an Items row adds into that row on Linux too: the tree kept its old row selected after
  the selection had moved, so the click added the frame to the element.

* The inline editor over a classic item takes the item's drawn box and corner radius, instead of the
  session's 100x20 minimum with a bare square native field.

* The scene is drawn under all panes on macOS 26 (`look.SetPanesOverlay`): the outline and inspector run
  full height to the window edges as glass, and the code panel fills the column between them from the
  bottom edge. The glass is tinted with the canvas colour, so the scene under it reads as muted, not clear.
  Settings > UI has "Glass panels over the scene" to put the panes beside the scene instead.

* gowt 0.15.7: toolbar image items draw as bare icons instead of the AppKit 26 bordered glass capsules, so
  they are small; every gfx window shares one display frame clock, and a hidden or covered window paints one
  catch-up frame when it shows again.

* The Add menu of the Items pane runs what it offers: its entries were emptied as the menu closed, and macOS
  sends the click of an item after that, so every entry did nothing. The menu is filled anew on each press.
  A classic diagram is offered the items and a scene the node kinds; a node added to the element takes a free
  spot and a white fill, so it shows on the canvas and drags.
* A click on a scene reaches what a transparent layer covers: the full-size overlay a mockup lays over a
  window no longer takes every press, and the selected node drags from anywhere on its box - a node with no
  `pos` of its own moving the nearest ancestor that has one.
* The "+" that a row of the Items pane shows on hover takes a click on the whole glyph: it is drawn at the
  right edge of the row, past the end of the column that holds it, and the pixels beyond that column used to
  count as no row at all.
* `penimport` reads what it used to only report: a `descendants` key of a node inside a nested instance
  (`outer/inner`) reaches that node instead of being counted as an id the file does not have; a pen theme
  (`themes` plus `theme` on a node or an instance) becomes `context <axis> <value>`, and a variable the file
  writes per theme becomes `${ctx.<axis> === "v" ? "..." : "..."}`, so every instance keeps the colors of its
  own theme; a fill image becomes `image "<url>" fit cover|contain|fill`, the picture of the box. The warnings
  that stay say what is lost: the stroke is drawn inside the box, per-side widths that differ are drawn as a
  1 point border on all four sides, and a shader fill names the `.glsl` file it would need.

* A library mounted by scheme (`--from-file "tenniarb-library://icons"`) is read-only: its text comes from
  the application folder or an installed copy, so an edit of its content is refused with a message instead
  of landing in a `.tenniarb-library` file of the workspace that the next load ignores. A library file
  opened as a document reads and pans, its window says why, and Save writes nothing; whether a file of the
  document can be written is one answer, not a check repeated in each menu handler.
* `design {op: "set"}` takes `index` for a property written more than once (`path`, `shadow`): 0-based,
  default the last one, an index the node does not have fails with the count of that property, and the
  answer names the index it changed. Deleting one of them with an empty `value` takes the same index.
* A scene has a context: `context <key> <value>` on an item, an element, a file or in the block of a `use`
  passes a value down the subtree, `context <key> ?= <value>` is its default, and an expression reads it as
  `ctx.<key>` - the way a theme or a radius is set once for a frame instead of being passed as a parameter
  through every component and every `use`. The place of insertion, the definition of the component and the
  block of the use apply in that order, a nearer declaration wins, and the values cross `use` and the content
  of a slot. `go/scene`, `go/exec` and the web renderer read it; the parity fixture `context` draws the three
  layers and the slot, so a divergence is a picture that differs; a `?=` on the root of the file a component is
  written in travels with it to another file, while a hard declaration stays in its own file. A `ctx.<key>` that
  nothing set, and any expression that comes out `undefined` or `NaN` (`${digits[0]}`), is now a diagnostic with
  the position of the node instead of that word in the picture.
* `design` writes a node into a block without taking the closing brace of the parent with it: `insert` and
  `set` of a new property put the command on a line of its own, so the next `delete` of a sibling no longer
  fails with `Wrong statements terminator` on a file whose `validate` was clean. `insert` takes the root of
  a file as its parent and a `use` that has a block, the two cases that answered "the parent has no block to
  insert into" and "insert takes an item or an element as its parent"; `refactor` moves a node into the root
  too. `replace_all` with a `node` searches that node only - without one it searches the whole file, as
  before, and now says so instead of finding the text in another frame.
* The ink of a `path` command is the whole ink of its shape: a shape that names a `color` is filled and not
  stroked, one that names a `border-color` is stroked and not filled, and only a shape that names no ink
  takes the one of the item. Taking the pieces one by one drew the dot of a tag twice - filled, then a ring
  in the colour of the item.
* The inspector scrolls again: `relayout` held the scrollable content to the width of the panel by
  writing `0` for its height too, and that threw away the height `Fit` had just measured, so a long
  inspector - Layout, Fill, Text, Border, Shape, Effects and the item defaults of an item - had nothing
  to scroll and showed its head only. Only the width is clamped now. A window test, `TestInspectorScrolls`,
  checks both halves: the content is taller than the pane and moves when the pane scrolls, and it stays
  inside the panel width the inspector is fixed to.
* The icons of `libraries/icons.tenn` are the icons lucide draws: the ends and corners of their strokes are
  `round`, which the set asks for `libraries/icons.tenn` in one line per icon, and the thirteen glyphs with a
  filled detail (`tag`, `key-round`, `vault` and ten more) write that detail as a second path with a
  `color`, since one path is either filled or stroked. A dot is a dot now, not a ring. The converter of
  `.pen` takes both, so the designs that use those glyphs show them as designed.
* `go/scene` reads the several `path` commands of an item and the `line-cap`/`line-join` of a stroke, as
  the web renderer does: a glyph of a shape library that draws a contour and a filled dot is two paths, and
  a library of outline icons asks for `round` ends and corners. The ink of a command is the whole ink of
  its shape - a shape that names a fill is filled and not stroked - and only a shape that names no ink
  takes the one of the item.
* The Code section hides the data of a classic `image "name" @(base64)` of an old diagram: a picture of
  megabytes shows as `@(image data 2.4 MB, hidden <digest>)`, a stub that parses and prints as tenn, and
  the bytes go back untouched when the pane, undo or autosave writes the document. The same stub is in
  the properties of a classic diagram and in the code of a scene element; an image from a file has no
  data and is shown as written.
* An item may carry several `path` commands, as it carries several `shadow`: each is a shape with the ink
  of its own command (`color` fills it, `border-color` and `line-width` stroke it, `fill-rule` sets the
  rule), the first is drawn under the rest, and a command that names no ink takes the one of the item. A
  glyph with a filled detail and an outlined contour - `tag`, `key-round` of lucide - is two paths, so the
  drawn shape is now the shape the library has. One `path` reads exactly as before. The web renderer reads
  it; `go/scene` follows.
* A picture put in a circle is inscribed: with `display circle` the ellipse now cuts the pictures its
  item draws with the title and the body, the way it draws the fill and the border. A classic circle with
  `@(logo|80)` in its title showed the picture across the whole box, so its corners stood outside the
  circle; the text stays uncut, since a classic circle carries a label wider than itself. The same rule is
  in the port of `go/scene` on the web.
* A stroke of a `.tenn` names its ends and corners: `line-cap` (`butt`, `round`, `square`) and `line-join`
  (`miter`, `round`, `bevel`), on a frame of an item, a `path` outline and a `link`. The canvas of a shape
  library asks for `round` at both - lucide draws its icons that way - and until now a round icon came out
  with square ends and sharp corners. Read on the web with a picture test, and in `go/scene` next.
* A document mounts a library of the application by name: `element "icons" --from-file
  "tenniarb-library://icons"` finds `libraries/icons.tenn` wherever the document lies, so a design no
  longer needs a relative path that only works from one folder. `c4` is mounted the same way, and `make app`
  puts the libraries of the repository into the bundle, so the application carries them: the notice of the
  icons travels with them. An installed library shadows the shipped one. The icons of a `.pen` come from the
  library now, and the generated Go table of them is gone.
* Undo puts the properties pane back on the code: a pane with the keyboard kept its draft from every
  redraw, so a Cmd+Z changed the model and left the old text on screen. The draft is kept only while the
  code echoes the edit the pane itself made; an undo, a redo or a control of the inspector says something
  else and the pane follows it.
* The test of an agent edit takes its offsets from the text the window holds, not from the bytes of the
  file: the window keeps the printed text, whose positions are rounded to two places, so a file offset
  landed in the middle of a command and the edit was refused.
* The pixel test of a title in the middle of a tall box asks for `Inter` by name, as the other one does: it
  fell back to whatever font the runner had, and failed on the Linux CI runner where that font is not the
  one of a Mac. The test environment registers Inter from files, so the metrics are the same everywhere.
* Six commands of the drawing order, in Edit > Arrange and in the context menu of the canvas: Raise and
  Lower move the selection one place in the order the items are drawn in, Bring to Front and Send to Back
  take it to the ends, and Layer Up and Layer Down move it between the layers of the format (background
  under the rest, hover above it). Each command is one undo step, and a block of neighbours keeps its own
  order.
* Importing a `.pen` leaves one file beside it, the `.tenn`: the `.map` and the `.vars` the converter wrote
  for its own use are gone from the import, and `pen2tenn -sidecars` writes them when someone wants to look
  at what the converter saw.
* A text of a `.pen` that grows of itself (`textGrowth: auto`) does not take the width of the sample it is
  a component of any more: the instance says `width hug`, so a tagline of the footer stays inside its column
  instead of standing 640 points wide in a 300 point brand block.
* `libraries/icons.tenn` is the icons of the lucide set as a library of the format: 2350 items, one per
  icon, with its path and view box, so a document mounts it with `--from-file` and takes a glyph by name -
  `use icons.zap as Bolt { width 24; height 24; border-color #0b1411 }`. `make icons` refreshes it from the
  `lucide-static` package and rewrites the licence notice beside it; the generator is `go/cmd/tennicons`, a
  tool of the repository, not generated code. The icons are ISC, and the ones derived from Feather are MIT:
  `libraries/LICENSES/lucide.txt`.
* A `.pen` icon of a library is imported as a vector, not as an empty box: the glyph becomes the `path` of
  an item with `view-box 0 0 24 24`, the pen fill colours the stroke (`border-color`) and the stroke of the
  library is scaled to the size of the icon, so a design with icons no longer leaves 314 placeholders of the
  right size. The glyph of an instance overrides the one of its component - the size presets of a design
  show different icons - and a name the library has not is a warning, with the item keeping its room.
* A `.pen` file that uses a component of a type the converter does not build - a `group`, for one - leaves a
  placeholder the size of that component instead of a point, so the layout around it stays as it was drawn,
  and the warning names the type rather than claiming the component is missing.
* A banner that names a diagnostic the fixer repairs - `title Gap and padding` instead of `title "Gap and
  padding"` - carries a **Fix** button: it quotes the words as one undo step and the banner goes away with
  it. A reader of the picture is not at a terminal, so the repair that only `tenniarb check -fix` knew about
  is in the window.
* `go/render` is gone, and `go/scene` is the one engine that draws and answers for a diagram. The tests
  that compared the two pictures go with it: the comparison stand did its work - the blank lines of a block
  title, the advance of the `@` before a picture, the width of a body line - and there is nothing left to
  compare against. What stays from it are assertions about the picture itself: every element of
  docs/Example.tenn builds and every item it places has a box, an item's size follows its text, and the
  export of an item carries its words.
* Nothing of the application, the edit session or the tools asks `go/render` for anything any more: the
  session takes its geometry through `go/geom` - answered by the canvas, or by `go/scenegeom` over the scene
  tree where no window draws - and builds its expression engine from that geometry. The old renderer is
  left to the tests that compare the two pictures, which is what the comparison stand is for.
* The inline editor reads the text of a property and prepares a body itself, with a copy of the preparation
  go/render does; a test holds the two to the same answers on the shapes a body takes. What the edit session
  still takes from the old renderer is its own fallback geometry, the expression engine it builds when the
  window gives none, and two options.
* `go vet` is clean again: taking `Point` and `Rect` out of go/render made every positional literal of them
  read as a foreign struct built by position, and a stale build cache hid the two hundred and five
  complaints. They name their fields now.
* The way an evaluated value reads as text (JavaScript's toString) is in `go/jsval`, shared by the editor
  and the renderer instead of living in one of them.
* The application speaks the geometry of `go/geometry` and measures the text of a classic diagram with the
  engine that draws it: what it still takes from `go/render` is a padding constant, the options of a session
  no window builds and a comment.
* A document opened in the window no longer builds a second engine: the session takes its boxes from the
  canvas, and the readout of an item's style (its colour, size, line width) comes from the model and the
  drawn box. What the old renderer is still asked for is nothing of the diagram on screen.
* The edit session of a classic diagram works on the boxes the canvas draws: `canvasGeom` answers
  `editor.Geom` from go/scene - the frame of an item, the line of a link as the distance to the segment
  between its ends, the drag preview, the step of the grid. The canvas is the one engine that draws the
  diagram and says where it is.
* The edit session asks the canvas where its items are - one interface, `editor.Geom` - instead of reading
  the drawables of the old renderer. The canvas answers from what it draws; a session without one still
  asks the boxes go/render built for it, so nothing changes for a caller that has no canvas yet.
* The canvas draws the line of a link being drawn from the boxes it draws itself, not from the line the old
  renderer kept for it: the application no longer asks go/render for anything of a diagram that is on
  screen.
* "Export text as html" builds the text from what the canvas drew - the words, their weight, their slant,
  their colour, the code and the links - instead of asking the old renderer for its own copy of the text.
  The markup differs here and there (a list is a real list now, not a row with a `*`), the words are the
  same.
* The shadow of the inspector is editable again: X, Y and blur were three fields in one row of a column that
  holds two, so X and Y were 13 points wide - a digit and a half - and the blur had no width at all and sat
  outside the panel. The pair keeps its row, the blur has its own with the word in front of it.
* A picture in a classic title keeps the advance of the `@` that names it, as the old renderer counted it:
  without that space every item with a picture in its title was five points narrower than before. `Circle
  image` of `docs/Example.tenn` now matches the old width exactly (213 points) and its mean is 1.4 where it
  was 5.0; `General info` goes from 0.84 to 0.27.
* The title of a classic item written as a block, `title %{` on its own line, is drawn without the newlines
  and the indentation of the block edges, as the old renderer drew it: they made an empty line above the
  text and one below it, so an item with a picture in its title was a line taller than before. `Circle
  image` of `docs/Example.tenn` comes down from a mean of 18.3 points off to 5.0, and `Backlinks` of
  `examples/anti-crm.tenn` from 7.9 to nothing.
* `tenniarb check -fix` rewrites a title written with spaces and no quotes, `title Gap and padding` as
  `title "Gap and padding"`, and says how many it quoted. The error about such a title now names that
  command, so the file can be fixed without knowing the format: `title takes one value: quote the words,
  title "Gap and padding" (tenniarb check -fix does it)`.
* Export as HTML, and the PNG the MCP tools hand out, draw what the canvas draws through go/scene: the old
  renderer no longer makes a picture of its own, so an export and the window show the same thing.
* A classic diagram works out the `width` and `height` an expression reads from the picture the canvas
  draws, not from a second drawing by the old renderer: the two pictures of the stand agree in 60 of 125
  elements now, against 56 before, and in 88 within a point, against 82.
* Ctrl and a drag of an item onto another item of a scene draws a link between them, as it always did in a
  classic diagram: the line follows the pointer, the item under it is framed green, and the drop writes
  `link A B` in the item that holds both. The line takes the style of the element, so a document whose lines
  are arrows gets an arrow. Two items of the same name get `source-index` and `target-index`, as the format
  asks.
* A message about a title with spaces shows the line to write instead of an example: a file that writes
  `title Gap and padding` used to be told `title "Sign in"`, which reads as if that were the value in it, and
  the file was told `title "Gap and padding"` would be right only by the shape of the sentence.
* The inspector keeps its width when the selection changes: `Fit` sized its content to the natural width of
  the widest row, the pane took that as the width it wanted (about 390 points instead of 272) and the window
  cut the right of every field - the third segment of `Fixed | Hug | Fill` and the `Y`/`H` of a pair were
  gone. The content is held to the room the panel has now, so a control that cannot wrap is cut, not the
  panel.
* The switch of the Items pane between the items and the component browser is two icons the size of a
  control, not two words: the header asks for about sixty points, so the pane fits a narrow sidebar.
* Element > Insert Component... offers the components a library writes as *elements*: `libraries/c4.tenn`
  marks eleven of them that way, and the picker listed only the two items inside them, because a use path of
  an element was refused. A component the library marks is offered as itself, an element that marks nothing
  is still a group of its items.
* The Items pane has a switch between the items of the element and a browser of what the libraries offer.
  A row of the browser carries a preview of its component, and the component can be dragged onto the canvas -
  the use is written where the pointer lands - or inserted with a double click at a free spot.
* A newline inside a `!(colour|text)` span of a classic body breaks the line, as go/render drew it: the
  lexer keeps that newline in the token, so the old renderer started a line there while the scene joined the
  two. Two elements of `anti-crm.tenn` line up with it.
* A title of a classic item reads the emphasis of the markdown, as go/render reads it: `*ProjectType*` is
  bold `ProjectType` and not the characters with the asterisks, `_ClassicProject_` is italic and a
  `` `code` `` span is monospaced. Every title of a classic diagram with markup in it changes the picture, and
  the web port follows.
* The frame of a classic item with a list is five points wider than its words, as go/render made it: the
  paragraph of a bullet carries a head indent of five, and the text the old renderer measured grew by it. Ten
  elements of the parity stand line up with it.
* A body of a classic diagram breaks its lines where go/render broke them, at the newline token of the
  markdown lexer and at the end of a heading or a bullet - not at every newline of the text. A body that
  opens `_` and never closes it loses the newlines to the emphasis in the old renderer, which draws it as one
  long line; the scene broke it into five, so an item of `anti-crm.tenn` was 324 points off and a
  documentation page of `Example.tenn` 218. A body that writes `\${...}` shows the syntax as written,
  instead of the model swallowing it.
* A `marker` of a classic item is drawn in front of its title again, with the space go/render put there: an
  emoji of a mind map was missing from the picture, and the box of the item was 27 points too narrow. The web
  port follows.
* The values a classic diagram reads left `go/render` for a package of their own (`go/classic`), the first
  step of removing the old renderer. The pictures are the same: the parity stand measures the same numbers.
* The box of a classic item is as wide as the text it measures: the scene rounded the width of a leaf up to
  a whole point, so a title of 22 characters was 8 points wider than the old picture and a box moved against
  its own frame. `go/render` kept the fraction, and so does the scene in a classic diagram; a scene still
  rounds to whole points.
* A `\n` written in a title or in the name of a classic item is a newline, as the old renderer read it: an
  item called `Text is \`code block\nwith new line\`` drew one long line 363 points wide instead of the four
  lines of the Swift picture.
* `$(...)`/`${...}` written in the title or the body of a classic item is evaluated again: an old file
  showed the source of the expression ("`Tasks: parent.items.filter(...)`") where the Swift app showed its
  value ("`Tasks: 9`"), because a `%{ ... }` text never reached the element model. The web port follows, and
  the parity fixture of the classic body holds both sides together.
* An inline picture of a classic item may be a TIFF, the format old screenshots keep: the decoders of the
  scene read it, so the item is drawn instead of an empty box saying the file is no picture.
* The frame of a selected item is the selector box of the Swift app again: the box of the item grown by 5
  points, rounded by 9, stroked by a dash of 5 on and 5 off with a glow of its own colour - blue, or green
  over the item whose text is being edited. The rubber band and the line of a link being drawn take the
  same dash and glow.
* A word wider than the box is broken by characters in the text and the body of a classic diagram, as the
  Swift app and `go/render` drew it: an old box grows down instead of the text running over its width. A
  scene keeps the word whole, as markdown does.
* The dots at the edges of the canvas, which mark the items outside the view, keep one size on screen at
  any zoom: they are laid out and drawn in view points now, so a zoomed-in diagram no longer shows
  dinner-plate dots and a zoomed-out one no longer loses them.
* A classic diagram keeps the line spacing of the Swift app: its lines are stacked by the SF ascent and
  descent `go/render` uses (1980 and 432 of 2048 of the font size, rounded up to the next point), not by
  the measurer's box, so the text of an old file sits on the baseline and in the box of its old picture.
  The type of a scene is untouched. `docs/Example.tenn` matches `go/render` item for item; the scene
  goldens are regenerated and the web port follows.
* A classic diagram is drawn closer to what `go/render` and the Swift app draw: the lines of a `body` are
  hard breaks instead of markdown soft breaks, `\n` written in a string is a newline, the text is inset
  by the same 4 points as a title and a list hangs no indent, and a box takes the generic grey `#424242`
  border of the old renderer instead of black. `docs/Example.tenn` lays out like the old picture; the
  scene goldens are regenerated and the web port follows.
* A classic diagram drawn through `go/scene` is read from the picture: the pointer, the quick panel,
  Goto Item and the size of the selection take an item's place from the offset the scene laid it out
  with, and a press, a band or a right click where the scene draws nothing no longer grabs the item the
  old renderer put there. The two renderers measure text differently, so the box `go/render` gives an
  item need not be the drawn one; the input of a classic diagram still runs through the session, which
  now asks the picture before it takes a press.
* gowt 0.15.6: the app builds with `CGO_ENABLED=1 -tags gowtcgo` by default, the native
  AppKit/CoreGraphics calls gowt measures about eight times faster than the purego backends; `CGO=0`
  keeps purego, and the cross-compiled packages stay on it.
* The canvas always draws through `go/scene`, a classic diagram included: the
  `TENNIARB_SCENE_CANVAS=0` rollback and the old `go/render` canvas are gone. Editing a classic diagram
  still runs on the session, which the scene follows.
* `go/jsoncanvas` reads and writes JSON Canvas 1.0 and converts both ways: `text` becomes an item
  with the first line as `title` and the rest as markdown `body`, `file` an `image` or a link item
  outside the workspace, `link` an item with a markdown link, `group` a container, and edges become
  `link` with `label`, `display arrow` and `route elbow` sides. Colours `1`..`6` take the nearest
  `.tenn` shade, and everything the format cannot hold is a warning. `canvas2tenn` and
  `tenn2canvas` in `go/cmd` run the conversion from the shell. The app opens a `.canvas` as a
  document and saves it back from the scene, listing what the format cannot hold before it is lost.

* The inspector is one panel for a classic item and a scene node: Layout, Fill, Text, Border and Shape
  are built from the same rows for both, the scene node gains the `Display`, `Layer` and border `Style`
  rows the classic item always had, and `Padding` reads the same field on either side.
* The Effects section of a scene node lists its `shadow` layers like the classic inspector does: each
  layer's X, Y, blur and colour, a button to drop one and one to add a layer, each write one undo step
  that leaves the file with exactly the layers shown; the `Shadow` row beside it keeps the `soft`,
  `floating` and `custom` choices.
* A classic diagram drawn through `go/scene` draws the `!(colour)` and `&(size)` markup of a title and
  a body instead of its syntax: `!(red|IN)!(green|tegrations)` is two coloured runs, `&(30|x)` makes
  its line taller and wider, `!()` and `&()` return to the item's colour and size, and the width and
  height of the item follow the runs. An unknown colour is a warning once and falls back to the text
  colour (`examples/anti-crm.tenn`, item "Architecture.Integrations").
* The web scene port lays out a classic diagram: `$(...)`/`${...}` come from the element model through
  the same `ExecutionContext` the old item renderer uses, the text inset is 4 and an item with no text
  is the eight-point dot, so the new classic fixtures of the parity stand match the Go golden.
* The web scene port draws the inline pictures of a classic diagram: `image "name" @(...)` is decoded
  and cached, an item nothing names takes the pixels of the picture, and `@(name|width)` in a `title`
  or a `body` draws it in the line, so the new `classic-image` fixture matches the Go golden.
* A classic diagram drawn through `go/scene` keeps its inline pictures: `image "name" @(...)` is
  decoded and cached like a picture file, `@(name)` and `@(name|width)` in a `title` or a `body` draw
  it inline, and an image the text does not name fills the box and sizes it by its pixels
  (`docs/Example.tenn`, item "Main Window").
* The `render` and `layout` MCP tools draw and lay out a classic diagram through `go/scene`, with the
  `$(...)`/`${...}` values of the element model: `layout` no longer refuses it, and its text line says
  "as a scene" like a scene element.
* Every classic diagram of the repository now loads and lays out through `go/scene`: a value the old
  renderer could not read is a warning instead of an error, a size below one falls back to the text,
  an item with no text keeps the eight-point dot `go/render` drew, and a link whose end is missing
  leaves the rest of the file drawn. `TestClassicFilesDrawThroughScene` guards it over
  `examples/`, `docs/` and `web/fixtures/`.
* A classic diagram drawn through `go/scene` keeps the text inset of the old renderer (4 on every
  side unless `padding` says otherwise), and a `title` with more than one argument draws the first, as
  it always has, instead of failing the whole file: the first steps of drawing classic elements with
  the scene engine (`docs/Example.tenn`, `examples/anti-crm.tenn` load and lay out).
* The classic inspector has a `Padding` row, and its Effects section lists every `shadow` layer of the
  item: the layers it writes, or those of the element's `styles { item }` when it writes none, with a
  button to add or drop a layer. The item defaults of the element get the same list, so a soft shadow of
  two layers is editable on either side.
* Choosing a style on a part of an instance replaces the style its `use-style` expression produces, so
  the row shows the choice afterwards; before, the words of the expression were written into the `at`
  block as style names and the row kept reading the value the expression still gave.
* The Shadow row of a scene shows `custom` when the node writes layers of its own, instead of `none`.
* The Code pane keeps the caret while the user types: the session redraws inside the edit it applies,
  before the edit is recorded, so the pane took the draft for a change of the code and put the caret
  back at the start after every keystroke.
* `padding` insets the text of an ordinary item, with or without `auto-layout`: one value for all sides,
  two for vertical and horizontal, four as top right bottom left. A hugging item grows by the padding.
* A drag, a resize, an align and the inspector write coordinates to 1/100 of a point, and saving keeps
  two decimals, so a file stops collecting float noise like `-549.527720208378` from a pointer or from
  the float32 positions the format reads.
* `layout quad` in a scene draws a link as a curve through its `pos` control point, and a link with
  `pos` but no `quad` bends as two straight segments, as a classic diagram does.
* `display` and `layer` work in scenes as they do on a classic diagram: `display stack|circle|no-fill|text|none`
  picks the shape of the box, and `layer background|hover` moves the picture under or over its siblings
  without touching the layout.
* An item that holds items is a box for them, not a label: it draws no name and no `body`, only a `title`
  if one is written, so `title ""` is no longer needed to keep a card unlabelled. A childless item
  outside a layout still shows its name, as a diagram does.
* The inspector writes a soft shadow in one choice: `Shadow` offers `soft` and `floating`, each putting
  two `shadow` commands on the selected scene node as one undo step, and `none` takes them away.
* A `shadow` whose offset is an expression the evaluator cannot resolve is skipped with a warning
  instead of crashing the build.
* "Attach image..." is on the canvas menu of a scene: the picture goes in as `image "path"`, a file
  from the workspace is linked, one from elsewhere is copied into `assets/` beside the document, and
  with nothing selected it becomes a new item.
* `shadow` may be written more than once on an item: every command is its own layer, so a soft shadow
  is a wide faint pass under a tight one instead of a single blur that only gets bigger.
* `link ... { route elbow top right }` draws a connector orthogonally: it leaves and enters the named
  sides with rounded corners, and the links that share a side spread along it, so a hub with satellites
  needs one link per tile instead of hand-placed paths.
* `line-style dashed|dotted` draws the border of a scene item and the line of a `link` dashed, as it does
  on a classic diagram; before, the scene ignored it and every frame was solid.
* Font files of `<config>/fonts` and of every `TENNIARB_FONTS` path are registered for the process at
  start, so a document names its own family (`font-family Manrope`) without a system install.
* MCP `design` and `refactor` refuse changes made from an outdated document snapshot instead of
  overwriting edits made by the user while the operation was being prepared. `refactor` also refuses
  files whose application has moved to a newer service.
* `design` reads unsaved changes in open libraries when resolving components.
* Closing a document stops when its mounted library cannot be saved, preserving the unsaved changes.
* Recovery keeps backup files when restoring a document fails and finds older backups when the newest
  recovery folder is incomplete.
* Save As reloads the scene when the document path changes within the same workspace.

A scene item can draw a raster picture from a file and be turned still: the two things a landing page
rebuilt in `.tenn` needs for its 55 screenshots and its tilted disc.

* `image "assets/photo.png"` on an item or on the root of an element puts a PNG, JPEG, GIF or WebP file
  into the box: `fit fill|cover|contain`, `corner-radius` and `clip` cut it, `opacity` and `hidden` work
  as before. `fit` reads on the same command after the path and as a command of its own. The path is
  relative to the file that writes it and may not leave the workspace; a missing file or an unreadable
  format (AVIF) is a warning and an empty item, so `check` and `validate` still pass. Decoded pictures
  are cached by path, size and mtime in a 512 MiB LRU, so a rebuild does not read them again.
* `rotate -20` on an item turns it by degrees clockwise about the middle of its box, picture or shape
  alike; the scene bounds follow the turned box, the auto-layout does not.
* An element root honours `width` and `height` now: they size the screen, and a root with no size takes
  the size of its picture.
* The classic `image <name> <base64>` of a diagram is unchanged.
* A bare `title` with spaces is an error that names the fix (`title "Sign in"`) instead of drawing only the
  first word.
* `color linear` on a `path` leaf fills the shape with the gradient, as on any other item, instead of the
  `"linear" is not a color` warning.

An agent's edit of a library comes into view where the library is shown, a click stops on the component
instead of falling into its parts, and there is a way to the place a component is defined.

* An edit of a file a window shows as a mounted element - `Libraries.ui_kit`, nested mounts included - is
  revealed in that window with the mounting element selected, instead of opening the file in a second window.
* Go to Component, in the Items menu and on the Component button of the inspector, shows the element that
  defines the component and selects the node it is drawn from.
* A click on an instance selects the component whole; a double click goes one level in, and a click never
  falls into the parts of a component on its own.
* Insert Component inserts into a screen that lives inside a mounted file: the window used to jump to the
  document's own root, as if every mounted ancestor made the screen a library.
* The context menus of an item hold their commands in Add and Move submenus instead of one long list.
* The banner is selectable and has a Copy button, so an error can be pasted elsewhere whole.
* Insert Component lists the components of a library: plates, the caption groups over them and the parts of
  a component are left out, and `kind Component` takes precedence when a library says which nodes are
  components.
* The inspector no longer panics when its scheduled refresh runs after the panel was rebuilt: sections and
  rows that are gone are skipped.
* The Align and Vertical choices of the inspector show none for an axis the item does not write, and
  choosing none clears that word instead of leaving the value the renderer would default to; the scene
  Align, Justify and border Style choices work the same way.
* An agent's edits are written to disk by the autosave within ten seconds of its last edit, instead of
  waiting for the human's Save: a run that dies, or an app that is replaced mid-session, leaves nothing
  only in memory.
* `TENNIARB_PPROF=127.0.0.1:6060` starts the Go pprof HTTP endpoint for CPU, heap and goroutine profiles.
  The listener is off by default. `tenniarb-service` takes the same variable (`127.0.0.1:6061` in
  `make install`), so the process that holds the loaded trees can be asked where its memory went.
* The MCP call log records what a call was asked, not only how big it was: the arguments (first 2000
  bytes), whether the call failed, the client (`opencode`, `codex`) and the workspace root. `make install`
  points it at `~/Library/Logs/Tenniarb/mcp-calls.log` and probes the profiler as well.
* `make install` registers the tenniarb MCP in codex (`make codex-mcp`) and Claude Code (`make claude-mcp`)
as it did in opencode, and writes the design skill into `~/.codex/skills`, where codex reads its own copy.

An agent can move and rename nodes of the whole workspace now, and the picker shows the components of the
libraries rather than the boxes they are drawn on.

* `refactor` renames or moves a node and rewrites every `use`, `at` and `replace` path that names it or a part
  of it, in every file that mounts it: a rename of the library button touched 236 places in 11 files. A move
  refuses where an instance-relative path names the node, and where the node ends a link.
* The component picker previews the chosen component, and the diagram canvas menu offers Insert Component...
  `edit` and `design` take `render` and `scale`, so the picture of what changed comes with the change, and
  `render` draws several elements in one call.
* Insert Component... lists the components of the libraries only, not the plates they sit on or the parts
  inside a component, and Up/Down, PageUp/PageDown and Home/End move the selection while you type the
  filter; the canvas menu calls it Insert Component... too.
* The inspector keeps its width - it cannot be dragged sideways any more - and it is wide enough for its
  widest row: the Fixed/Hug/Fill segments, a pair of fields and a colour value are whole, not cut at the edge.
  A long name, path, list of styles or animation wraps inside the panel instead of scrolling it sideways.
* A node a component can be made from - `kind Component`, or one that declares parameters - has a puzzle
  icon in the Items tree, so a component is not taken for a plain group.
* A design op that reads a node of a mounted file reads it in the context of its entry, so a part of a board
  finds the names of the master document; properties in a `use` block are replaced, not duplicated.
* A node is listed once when two documents mount its file.
* The design skill has the numbers of a desktop screen (type scale, spacing grid, control heights, window and
  panel widths) and the direction step before drawing: audit, direction, then passes in an order that stops
  a screen looking generated.
* The QA driver's reset closes every window and reopens the document the application was started on, and the
  helper windows before the documents, so each test starts from one clean window.

## Version 2.3.0

The tools speak in numbers now: a layout report without a picture, reads bounded by bytes, and edits by node
path. A scene without a rasterizer measures its text, so the same report works where no CoreGraphics is.

* `layout` reports the size of a scene, the box of every item a few levels deep, the items that leave their
  parent or their plate, and overlapping siblings - once each with a count, and `ok:` when nothing leaves.
* `read` is bounded by 12 KB rather than 400 lines and points at the node paths to read by, several nodes in
  one call; a workspace search is bounded by 6 KB, and the whole-file read is capped the same way.
* `design` changes a file by node path: set a property, move by a delta, insert, delete, replace_all. A node
  written in a mounted file is refused there, and the file that writes it is named.
* Reads follow `--from-file` and give the render the computed geometry; an edit of a mounted element writes to
  its own file, props and new items alike.
* The listing of a workspace skips `node_modules` and what `.gitignore` skips, and is cut where an agent stops
  reading, with the name of the call that lists the rest.
* Every tool call is logged by default (`$TMPDIR/tenniarb-mcp-calls.log`, `TENNIARB_MCP_LOG` for another path,
  `off` to disable), so a run is measured by the bytes it returns, not by the agent's report.
* `guide` lists its sections instead of printing the whole reference, and the skill carries the syntax of a
  screen, so a first drawing needs no separate lookup.
* The new-board recipe is written in the order that passes first: an empty file takes the body, then the
  board is mounted, then the body names its entry.
* Group and ungroup the items of a screen: one item the canvas moves, copies and deletes as a whole, and a
  `use` may join a group. Edit > Group (Cmd+G) and Ungroup (Cmd+Shift+G), one undo step each.
* Unsaved work survives the app being told to stop: the documents go to recovery and are offered at the next
  start.
* A mounted library gets a window before an agent edits it, so the work is never out of sight.

## Version 2.2.0

* The skill says what a node inherits - font size, weight and text colour go down the tree, colour, size and
  padding do not - and when a path or a style block paints, so an agent stops painting a wrapper that has
  nothing to paint.
* A press inside the selected item that lands on its child moves the item, as before, instead of selecting
  the child.
* A new item lands where the empty canvas was clicked, and the view keeps its zoom.

## Version 2.1.0

An agent's edit waits for the human now: the window shows it as edited and the file is written only when you
save, so nothing changes on disk behind your back. Switching elements in the outline keeps the zoom, and the
browser editor zooms with two fingers on a touch screen.

+ An edit an agent makes through MCP stays unsaved: one undo step in the window, the title says "Edited", and
  the file on disk is written by Save (or by closing the window with the edits kept), never by the autosave.
+ The outline keeps the zoom as it switches elements, and each element returns to the viewport it was left in;
  only the first element of a document is fitted to the window.
+ Group and ungroup in a screen: the selected items become one item, which the canvas moves, copies and
  deletes as a whole; Ungroup puts them back where they were. Edit > Group (Cmd+G) and Ungroup
  (Cmd+Shift+G), and the canvas menu. One undo step each.
+ A file an agent edits opens in the window: an edit of a file no window shows opens it with Follow on, so
  the work is never out of sight. Settings turns this off with "Open files an agent edits".
+ `get_state` follows `.gitignore` instead of a hard-coded list: the files from the file system root
  down to the workspace say what the walk leaves out, so a project root that also builds a front-end
  still gives its design files, and a `packages/` directory is still searched.
+ `layout` says `ok: nothing leaves its parent or its plate` when it finds nothing: an empty report read
  as "not checked" and cost a run a dozen extra calls.
+ The skill's recipe for a new board is the one that passes on the first try: a minimal file with no
  library names, the mount in the entry file, then the body with `entry` and the library names - both
  of those resolve only through a mount that exists.
+ A file of zero length takes the body in one `edit` with an empty `find`, as a new file does: the
  recipe for a board creates the file, mounts it, then adds the `entry` line.
+ A search across the workspace (`get_state {find}` without a file) stops at 6 KB with the hint to make
  the word longer or to name one file: a word as common as "Button" found a hundred nodes in eight files.
+ `layout` answers with estimated text metrics where the platform has no CoreGraphics, as on the Linux
  and Windows CI, instead of refusing to lay anything out: a scene without a window still has boxes.
+ The QA driver's reset closes every window and reopens the document the application was started on, so
  each test starts from one clean window instead of the pile the tests before it left.
+ The component picker previews what is chosen: the component as the canvas draws it, beside the list,
  and its filter field spans the popover.
+ A component can be inserted from the canvas menu of a diagram: the element becomes a scene, as it does
  for a new screen; an element with links is refused, a scene drawing none.
+ `design` reads a file in the context of its entry document: the names a library gets from the document
  that mounts it resolve, as they do in the canvas, so a `use` path of a part works.
+ A property written in the block of a `use` is replaced where it stands: `design {op: "move"}` moved a
  `use` and left two `pos` lines.
+ `refactor` renames or moves a node and every `use`, `at` and `replace` path that names it, in every
  file that mounts it, as one change: renaming `Libraries.ui_kit.Actions.Button` in the foundation
  library updated 236 places in 11 files, and moving it into `Forms` kept 0 errors.
+ `render` draws several elements in one call (`elements`), and `edit` and `design` take `render` to draw
  an element after the change, so checking a change costs one call instead of two.
+ Renaming an item in the tree shows the field above the row instead of under it: gowt 0.15.3 raises
  the inline editor over the native outline rows on macOS.
+ A search lists a node once even when several documents mount its file: the trees of two documents
  parse that file separately, so the same library was printed under each - 31 repeats for "Avatar".
+ A search of the whole workspace lists a mounted file once, in the document that mounts it, and leaves
  out the files that have no match: 27 lines of "nothing named like" and every duplicate went away.
+ `layout` and `render {inspect}` no longer report a plate as an overlap with what is drawn on it, nor a
  status marker hanging 2 units over the icon it sits on as a problem: both are on purpose, and a run
  spent its calls on them. A component leaving its "§ ..." plate is still reported.
+ `guide` without a topic returns the examples and the list of sections, not the whole 16 KB reference:
  a run asks for the section it needs by number or heading word.
+ `read` stops at 12 KB as well as at 400 lines: a board file can be 700 KB with long lines, and a
  whole-file read of it used to come back as 50 KB of text. Node and mounted-element reads are cut the
  same way, with the hint to read one node.
+ The first call of a run is cheap: `get_state` without a file stops after about 12 KB and points at
  `get_state {file}` and `find`, instead of listing every node of the workspace (107 KB on this tree).
+ Every tool call is logged to a file in the temporary directory (1 MB, then rolled to `.1`;
  `TENNIARB_MCP_LOG` picks another path, `off` silences it), so a run can be measured after the fact.
+ Stopping the app with a signal (a `make install`, a restart, a kill) keeps the unsaved work: every
  window with changes, and every file it mounts that it holds unsaved, goes to
  `~/Library/Application Support/Tenniarb/recovery/<run>/` with a manifest. The next start offers it
  back once and opens each file with the kept text as unsaved changes.
+ An edit of a library a board mounts opens that library in a window first, so the change belongs to a
  document: it has an undo and a save there, and every board that mounts the file shows the same text.
  Before, an agent edit of a library nobody had open went straight to disk, with no draft and no undo.
+ Agents change a file by operations on nodes: `design` takes `set`, `move`, `insert`, `delete` and
  `replace_all`, addresses nodes by the paths `get_state` prints, and applies the whole call as one change
  (one undo step in the window), with nothing written if the result adds an error.
+ The design skill carries the syntax of a screen itself: one file to read before drawing, the reference
  files only for a property it does not list, the library, a full recipe or a diagram. `SKILL.md` was
  6.8 KB and a run read 38.5 KB of skill; now the first screen costs one read of about 11 KB.
+ `layout` answers with a summary by default: the scene, one line per top-level item and the problems
  (`left its parent`, sits on a plate and leaves it, overlaps), each once with a count; `depth 3` asks
  for the box of every item. A 1920×1080 board went from 5 862 bytes to 682.
+ Agents get numbers instead of guesses: `read` of an element with `--from-file` returns the content of the
  mounted file (a path into it returns the node), and `render {inspect: true}` adds the geometry — sizes,
  boxes, the items that leave the plate they sit on, overlapping siblings. `layout` gives the same numbers
  without drawing a picture, and `read` takes several paths in one call.
+ The design skill tells an agent to change a file with `edit`, not with its own file tools: a change made
  behind the app has no undo step and the window cannot show it to you.
* The browser editor, the live demo of the site, zooms with a pinch: two fingers over the canvas, one finger
  still pans it.
* A press inside the item selected in a screen moves it, even where a child covers all of its picture; a
  second click goes into the child, as before.
* Check for Updates: a build from a source checkout no longer compares as a version older than a release, and
  a tag of digits only is not taken for a version.

## Version 2.0.0

The application is written in Go now: one binary for macOS, Windows and Linux, with the same `.tenn` format
and the same calculation engine. The Swift app stays in the repository as history and is no longer shipped.

+ Components and parameters: `kind Component`, `export let`, values set on a `use`, and `${…}` expressions
  evaluated in the component instance.
+ Named styles with `use-style`, groups of styles (`one-of`/`any-of`), and the cascade in declaration order.
+ Slots: a slot declared inside `replace` is filled from the same `use`; a named slot of a component a
  wrapper uses is passed through by its name.
+ Animations: `animation <name> <duration> [easing] [repeat]` with frames; the editor plays them, the SVG
  export keeps `repeat`, a PNG is the first frame.
+ Path segments in double quotes, so a name with punctuation is addressed as written: `at "2 Пространства - пусто"`.
+ `width`/`height` accept an expression that gives a number or `hug`/`fill`; animation frames accept expressions.
+ Export pages: every element of a file as a PNG file, or as a page of one PDF.
+ Interactive HTML export inlines the files a document mounts with `--from-file`: the page draws anywhere,
  not only next to the files it mounts. The browser bundle draws an element whose content is a `use`.
+ Compare with Git: a tree of changed nodes (added, removed, changed, moved) with the old and the new value,
  and Revert to HEAD as a single undo step.
+ `suggest` reports what could be tidied (components from repeats, named styles, dead commands) and applies a
  finding with a preview and one undo.
+ MCP for agents: `get_state` names the kind, parameters, styles, groups and use arguments of a node; `gen`
  prints the text a component template generates; `suggest` reports; a comment on a part a document shows from
  a mounted file belongs to that file.
+ Builds: unsigned packages for macOS on Apple silicon (dmg and app zip), Windows (zip) and Linux (tar.gz); macOS
  asks to allow the app in Security, Windows shows a SmartScreen warning.

### Cross-platform application

+ Native on macOS, Windows and Linux through the `gowt` toolkit.
+ The same outline, inspector, canvas, scene renderer and export as the macOS app.
+ Editor with the calculation engine, styles, components, animations, undo/redo, quick styles, settings,
  Open Recent, autosave, print, and MCP for agents.

## Version 1.4

+ Resize the selected item with the keyboard: Shift+Arrows changes width/height by the grid step, Cmd+Arrows resizes around the center.
+ Export as interactive HTML.
+ Closed hand cursor while panning the diagram, open hand when Space is held over an empty place.
* Smoother resize with the keyboard: only the changed dimension is written, size is taken from the visible bounds.
* Code is moved to Swift 6 with strict concurrency checking, controllers are split into separate files.


### Cross-platform app (experimental)

Tauri 2 app built from the TypeScript port in `web/`, released with the same version number as the macOS app. Reads and writes the same `.tenn` files as the macOS app.

+ Builds for macOS (universal dmg), Windows (NSIS installer) and Linux (AppImage, deb). Builds are unsigned.
+ Editor with the calculation engine, outline, properties panel, quick styles, undo/redo, zoom.
+ Menus and shortcuts of the macOS app, Settings window, Open Recent, autosave, Print.
+ Export to HTML, interactive HTML, PNG, JSON, and PDF through the print dialog.
+ About dialog with name, version, copyright (Help menu on Windows/Linux).
* Experimental: the macOS app stays the reference implementation. Pixel-exact rendering is not a goal, JavaScript in documents runs in the app page (no sandbox), no file versions browser (macOS only).


## Version 1.3.4

* New file icon.


## Version 1.3.3

+ Pinch to zoom on the trackpad.
+ Zoom controls (-, 100%, +) in the title bar, View > Zoom In/Zoom Out/Reset Zoom.
* New application icon.
* Standard system selection in the element outline.
* Quick edit field has a borderless look.
* Window UI is created in code instead of a storyboard.


## Version 1.3.2

* Markdown rendering moved to the cmkdown package.
* Fix a few listener leaks.

## Version 1.3

+ Support Quick Style context menu
+ Allow to define line shadows
- Disable by default popup menu


## Version 1.2

+ Support for corner-radius properly - to control from round corners to flat ones.
+ Support for line-spacing properly - to control text display spacing 
+ Support for Markdown font sizing - &(size|?Text)
+ Ignore links on align operations.
+ Paste as Item/ Paste as Item set actions.
+ Select all items/ Select all link actions.
+ Move only right on duplicate and copy/paste
+ Support apple mouse scroll to drag canvas.
* Use #colors for background in preferences.
+ Support Zooming of diagram canvas.



## Version 1.1.1

* Stack item now looks better with shadows.
* Fix few minor font size glitches.
+ Global styles context menu with some usefull operations.
+ Various size calculation fixes
+ Fix popup display

## Version 1.1

Fixed bugs:
* Element deletion was not used Undo/Redo.
* Support Copy/Paste on element tree outline.
* Auto selection of items after addition, and other operations.
* Fix floating point number rounding.
* Fix link doubling when do duplicate.
* Fix concurency issues with calculation engine operations.

Improvements:
* Improve parsing performance, up to 2x for some files.
* Support of embedded images.
* Support for Markdown highlighting.
    * Bold/Italic/Strike
    * Code style
    * Color enhancements.
* Links now could be drawn with quad curved style.
* Advanced text positioning.
* Context menu enhancements:
    * Context menu always on selected item.
    * Context menu for selection.
    * Move Front/Back.
    * Align modes for edges.

Selection improvements:
* Option + Click, select all items with outgoing relatives.

Editing improvements:
* Cmd+Enter -> edit value field for item.

Breaking changes:
* Positioning of items changes to grow down instead of grow up, so some diagrams could move up/down.

