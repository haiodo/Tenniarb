# Демонстрации

Сценарий - текстовый файл шагов, драйвер `demos/driver` выполняет его на текущей ОС и пишет
`out.mp4`, `steps/NN-имя.png`, `logs/` и `run.json`. Формат шагов и требования - `docs/spec/demos.md`,
раздел DEM-02.

## Запуск

```bash
make demo SCENARIO=demos/scenario/smoke.txt   # запись на текущей ОС
make demo-ci                                  # smoke в контейнере без записи
```

`make demo` собирает драйвер в `.work/demos/` и запускает приложение из `build/go/app`
(`APP=<путь>` переопределяет бинарь). Каждый прогон начинается с чистого `board.tenn` и чистого
конфига в каталоге артефактов, поэтому шаги повторяют один и тот же экран.

## Что нужно ОС

| ОС | Ввод | Запись |
|---|---|---|
| Linux | `xdotool` и `xwininfo` (`x11-utils`) в `PATH`; без `DISPLAY` драйвер сам поднимает `Xvfb` и `openbox` | `ffmpeg` с `x11grab` |
| macOS | разрешение Accessibility у терминала (`CGEventPost`), разрешение Screen Recording на запись | `ffmpeg` с `avfoundation`, кадр обрезается по окну |
| Windows | ничего сверх `SendInput` | `ffmpeg` с `gdigrab` |

macOS и Windows собираются кросс-компиляцией, но прогон на них выполняет владелец: в CI этих ОС нет.

## Как добавить шаг

1. Шаг - метод интерфейса `input` (`driver/scenario.go`) плюс ветка в `perform` (`driver/main.go`).
2. Ввод по ОС - `driver/input_linux.go`, `input_darwin.go` (cgo), `input_windows.go` (syscall).
3. Особенность ОС в сценарии закрывается префиксом строки: `darwin:key super+s`.

Координаты шага - от клиентской области окна; `window W H` задаёт её размер и проверяется до
первого шага.
