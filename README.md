# Hotkey App

A small Windows app that types saved text when you press a keyboard shortcut.
You add and change shortcuts in a window, with no code to edit.

## Install

1. Install [AutoHotkey v2](https://www.autohotkey.com/).
2. Download `HotkeyApp.ahk` and put it in a folder of its own.
3. Double-click it. A green **H** icon appears near the clock.

To start it at login, press `Win+R`, type `shell:startup`, and put a shortcut to
`HotkeyApp.ahk` in the folder that opens.

## Use

Press **Ctrl+Alt+M** to open the window.

- **Add**: press the keys you want, write the text (one or more lines), and click Save.
- **Change / Delete**: click a shortcut in the list first.
- **Press Enter after the text**: useful for sending chat messages.

It comes with one example: **Ctrl+H** types "Hello sir".

Two extra options:

- The Insert key takes a screenshot (Print Screen). On by default.
- Tapping left Alt alone types "hello" and presses Enter. Off by default.

Closing the window keeps the shortcuts working. To stop them, right-click the
**H** icon and choose **Pause shortcuts** or **Quit**.

## Good to know

- Shortcuts are saved in `HotkeyApp.ini`, next to the script, as plain text.
  Do not store passwords in it.
- It cannot type into programs that run as administrator, unless it does too.
- Running `HotkeyApp.ahk /auto` from Task Scheduler every few minutes reopens the
  app if it was closed by accident. It stays closed after **Quit**.
