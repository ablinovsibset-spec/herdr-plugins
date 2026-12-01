# herdr-plugins

Коллекция плагинов для [Herdr](https://herdr.dev). Каждый плагин лежит в своей папке, её имя совпадает
с `id` плагина, поэтому TUI `herdr` ставит плагин как субдиректорию репозитория.

| Плагин | Что делает |
|---|---|
| [`files-drag`](files-drag/) | Любой ряд панели Files (файл или папку) можно перетащить на терминальную панель: Herdr печатает абсолютный путь в кавычках, без Enter. |

## Установка

Нужен TUI `herdr` ≥ 0.9 (`herdr plugin --help`) и запущенный Herdr desktop — клоны создаёт сам Herdr:

```sh
herdr plugin install ablinovsibset-spec/herdr-plugins/files-drag
herdr plugin action invoke files-drag.install
```

Для локальной проверки без публикации плагин линкуется своей папкой:

```sh
herdr plugin link /abs/path/to/herdr-plugins/files-drag
```

Детали, refresh, откат и ограничения — в README плагина.
