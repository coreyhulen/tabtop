# tabtile

A Mac tile manager whose workspaces work like Chrome tabs. `tabtile` is a working name.

This is step 1: the engine that switches workspaces by parking windows off screen,
and a tool that times it on your real apps.

## Try it

    swift test
    swift build -c release
    .build/release/tabtile doctor
    .build/release/tabtile bench
    .build/release/tabtile parktest

Quit AeroSpace before `bench` or `parktest`. Your windows will jump around for a few seconds, then
go back. If anything goes wrong, run `.build/release/tabtile restore`.

The terminal app you run it from needs Accessibility permission. `doctor` tells you.

## Layout

- `TileCore`: parking math, timing stats and crash-recovery file. No window calls.
- `TileEngine`: one thread per app, so a hung app only delays itself.
- `tabtile`: the command-line tool.

It uses one private macOS call, `_AXUIElementGetWindow`, to identify windows.
