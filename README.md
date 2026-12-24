# herdr-plugins

Коллекция плагинов для [Herdr](https://herdr.dev). Каждый плагин лежит в своей папке, её имя совпадает
с `id` плагина, поэтому TUI `herdr` ставит плагин как субдиректорию репозитория.

| Плагин | Что делает |
|---|---|
| [`files-drag`](files-drag/) | Любой ряд панели Files (файл или папку) можно перетащить на терминальную панель: Herdr печатает абсолютный путь в кавычках, без Enter. |
| [`branch-switch`](branch-switch/) | Имя ветки в заголовке панели становится кликабельным: всплывающий список веток репозитория этой панели с фильтром и кнопкой fetch (клик, `cmd-shift-g` или палитра), выбор сразу выполняет `git switch`, ошибка git показывается в списке. |
| [`space-folder`](space-folder/) | «+» в сайдбаре Spaces и `cmd-n` спрашивают, в какой папке жить новому space: штатный системный диалог выбора папки, выбранная папка становится рабочей папкой нового space (терминалы, Files, авто-имя); Esc ничего не создаёт, на удалённой машине — как раньше. |
| [`plantuml-preview`](plantuml-preview/) | PlantUML-файлы (`.puml`, `.plantuml`, `.pu`, `.iuml`, `.wsd`) открываются как текст, а переключатель **Preview / Source** под заголовком панели Files рисует все диаграммы файла прямо в панели: Fit и масштаб, тёмная и светлая палитры, живое обновление при сохранении. Установщик сам скачивает нативный движок PlantUML — без Java и Graphviz — и два файла шрифтов, которые ищет SVG-рендерер Herdr: без них Herdr на Linux, не найдя системных шрифтов, рисует диаграмму без текста (нужен Herdr desktop ≥ 0.1.21). |
| [`link-to-editor`](link-to-editor/) | Cmd-click (Ctrl-click) по пути файла в любом терминале открывает файл во внешнем редакторе на строке и колонке, которой путь кончается: девять пресетов находятся сами (или своя команда с `{path}`, `{line}`, `{col}`, `{repo}`), а режим «Herdr» возвращает ссылки штатному открытию без удаления плагина (нужен Herdr desktop ≥ 0.1.21). |

## Установка

Нужен TUI `herdr` ≥ 0.9 (`herdr plugin --help`) и Herdr desktop. Четырём плагинам из пяти на установке
нужен запущенный Herdr desktop — клоны создаёт сам Herdr; `link-to-editor` ставится и без запущенного
приложения (отличие от остальных — в README плагина):

```sh
herdr plugin install ablinovsibset-spec/herdr-plugins/files-drag
herdr plugin action invoke files-drag.install
herdr plugin install ablinovsibset-spec/herdr-plugins/branch-switch
herdr plugin action invoke branch-switch.install
herdr plugin install ablinovsibset-spec/herdr-plugins/space-folder
herdr plugin action invoke space-folder.install
herdr plugin install ablinovsibset-spec/herdr-plugins/plantuml-preview
herdr plugin action invoke plantuml-preview.install
herdr plugin install ablinovsibset-spec/herdr-plugins/link-to-editor
herdr plugin action invoke link-to-editor.install
```

Для локальной проверки без публикации плагин линкуется своей папкой:

```sh
herdr plugin link /abs/path/to/herdr-plugins/files-drag
```

Детали, refresh, откат и ограничения — в README плагина.
