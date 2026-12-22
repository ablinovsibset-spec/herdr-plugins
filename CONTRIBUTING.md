# Contributing

## main защищена

Прямые пуши в `main` запрещены настройками Branch protection на GitHub — в том числе для админов;
force-push и удаление ветки тоже выключены. Изменения поставляются только через pull request:

```sh
git switch -c my-change
# … изменения …
git push -u origin my-change
gh pr create
gh pr merge --merge          # merge-коммит, как в истории репозитория
```

Ревью не обязательно: PR можно мерджить сразу после зелёных тестов. Если нужна вторая пара глаз —
запросите ревью у `@ablinovsibset-spec`.

## Перед PR

```sh
bash files-drag/tests/run.sh              # установщик files-drag против заглушки herdr-app
bash branch-switch/tests/run.sh           # установщик branch-switch
bash branch-switch/tests/logic/run.sh     # логика веток, node --test
bash space-folder/tests/run.sh            # установщик space-folder
bash space-folder/tests/logic/run.sh      # логика решений, node --test
bash plantuml-preview/tests/run.sh        # установщик plantuml-preview против заглушек herdr-app/curl
bash plantuml-preview/tests/logic/run.sh  # логика превью, node --test
bash link-to-editor/tests/run.sh          # установщик link-to-editor
bash link-to-editor/tests/logic/run.sh    # решения обработчика ссылок, node --test
```

Эти же сьюты плюс shellcheck гоняются в CI (`.github/workflows/tests.yml`) на каждый пуш и на каждый
PR — матрицей ubuntu-latest (Bash 5 + GNU-утилиты) и macos-latest (Bash 3.2 + BSD-утилиты); обе ноги
обязательны для мерджа. Локальный прогон перед PR не обязателен, но экономит круг туда-обратно.

То, что автотесты не покрывают (drag, popup, хоткеи, превью PlantUML в панели Files, настоящее
клонирование модов), проверяется руками через `herdr plugin link` — см. README плагина.

## Стиль

- Коммиты: английский императив в сабже, детали — в теле.
- Плагины: `herdr-plugin.toml` — тонкая обёртка над `install.sh`, сам скрипт работает standalone,
  идемпотентен и поддерживает refresh/uninstall.
- Документация для агентов: `AGENTS.md` и `docs/agents/`; пользовательская — README на русском.
