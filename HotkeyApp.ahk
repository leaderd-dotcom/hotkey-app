; Hotkey App - all shortcuts in one place.
; Open the window with Ctrl+Alt+M, or double-click the green H icon near the clock.
; Your shortcuts are saved in HotkeyApp.ini, next to this file.
#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
Persistent

APP_NAME := "Hotkey App"
VERSION := "1.1.0"   ; raise this for every upload, or nobody gets the update
UPDATE_URL := "https://raw.githubusercontent.com/leaderd-dotcom/hotkey-app/main/HotkeyApp.ahk"
UPDATE_EVERY := 4 * 60 * 60 * 1000   ; 4 hours
UPDATE_RETRY := 10 * 60 * 1000       ; 10 minutes, when the window was open
MENU_KEY := "^!m"
INI_FILE := A_ScriptDir "\HotkeyApp.ini"
STOP_FILE := A_ScriptDir "\HotkeyApp.stopped"   ; exists after the user chose Quit
SHOW_MSG := DllCall("RegisterWindowMessage", "Str", "HotkeyApp_ShowWindow", "UInt")

; "/auto" = started by the every-5-minutes check, not by a person.
startedByCheck := A_Args.Length > 0 && A_Args[1] = "/auto"
if startedByCheck && FileExist(STOP_FILE)
    ExitApp

; Only one copy may run. A second start just opens the first one's window.
appMutex := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", "HotkeyApp_OneCopy", "Ptr")
if A_LastError = 183 {
    if !startedByCheck
        PostMessage(SHOW_MSG, 0, 0, , "ahk_id 0xFFFF")
    ExitApp
}
if FileExist(STOP_FILE)
    FileDelete(STOP_FILE)

Shortcuts := []          ; each one: {key, text, enter}
ActiveKeys := []         ; keys currently switched on
InsertIsPrintScreen := true
AltTapHello := false
AutoUpdate := true
Paused := false
DialogOpen := false

LoadSettings()
BuildTray()
BuildWindow()
OnMessage(SHOW_MSG, (*) => ShowWindow())
Hotkey(MENU_KEY, (*) => ShowWindow(), "S")   ; "S" = works even while paused
ApplyShortcuts()
SetTimer(CheckForUpdates, -30000)
if A_Args.Length > 0 && A_Args[1] = "/updated"
    TrayTip("Updated to version " VERSION, APP_NAME)

; ---------- The two special keys ----------
#HotIf InsertIsPrintScreen
Insert::PrintScreen
#HotIf AltTapHello
; An unused key hides the Alt tap from the window. Otherwise its menu opens and eats the "H".
~LAlt::Send "{Blind}{vkE8}"
~LAlt Up:: {
    if A_PriorKey = "LAlt"
        Send "Hello{Enter}"
}
#HotIf

; ---------- Saving and loading ----------
LoadSettings() {
    global InsertIsPrintScreen, AltTapHello, AutoUpdate
    if !FileExist(INI_FILE) {
        Shortcuts.Push({key: "^h", text: "Hello sir", enter: false})
        SaveSettings()
        return
    }
    InsertIsPrintScreen := IniRead(INI_FILE, "Settings", "InsertIsPrintScreen", "1") = "1"
    AltTapHello := IniRead(INI_FILE, "Settings", "AltTapHello", "0") = "1"
    AutoUpdate := IniRead(INI_FILE, "Settings", "AutoUpdate", "1") = "1"
    count := Integer(IniRead(INI_FILE, "Settings", "Count", "0"))
    Loop count {
        section := "Shortcut" A_Index
        key := IniRead(INI_FILE, section, "Key", "")
        if key = ""
            continue
        Shortcuts.Push({
            key: key,
            text: Decode(IniRead(INI_FILE, section, "Text", "[]")),
            enter: IniRead(INI_FILE, section, "Enter", "0") = "1"
        })
    }
}

SaveSettings() {
    ; Write a new file first, then swap it in, so a crash cannot lose the old one.
    out := "[Settings]`r`nInsertIsPrintScreen=" (InsertIsPrintScreen ? 1 : 0)
        . "`r`nAltTapHello=" (AltTapHello ? 1 : 0) "`r`nAutoUpdate=" (AutoUpdate ? 1 : 0) "`r`nCount=" Shortcuts.Length "`r`n"
    for item in Shortcuts
        out .= "[Shortcut" A_Index "]`r`nKey=" item.key "`r`nText=" Encode(item.text)
            . "`r`nEnter=" (item.enter ? 1 : 0) "`r`n"
    temp := INI_FILE ".new"
    if FileExist(temp)
        FileDelete(temp)
    FileAppend(out, temp, "UTF-16")
    FileMove(temp, INI_FILE, true)
}

; Several lines of text have to fit on one line of the settings file.
Encode(text) {
    text := StrReplace(text, "\", "\\")
    text := StrReplace(text, "`r`n", "`n")
    return "[" StrReplace(text, "`n", "\n") "]"
}

Decode(value) {
    value := SubStr(value, 2, -1)
    value := StrReplace(value, "\\", Chr(1))
    value := StrReplace(value, "\n", "`n")
    return StrReplace(value, Chr(1), "\")
}

; ---------- Switching shortcuts on ----------
ApplyShortcuts() {
    global ActiveKeys
    for key in ActiveKeys
        Hotkey(key, "Off")
    ActiveKeys := []
    failed := ""
    for item in Shortcuts {
        try {
            Hotkey(item.key, MakeTyper(item), "On")
            ActiveKeys.Push(item.key)
        } catch {
            failed .= "`n" NiceKey(item.key)
        }
    }
    if failed != ""
        TrayTip("These shortcuts could not be switched on:" failed, APP_NAME)
}

MakeTyper(item) => (*) => TypeText(item)

TypeText(item) {
    SendText item.text
    if item.enter
        Send "{Enter}"
}

NiceKey(key) {
    name := ""
    while key != "" && InStr("^!+#", SubStr(key, 1, 1)) && StrLen(key) > 1 {
        name .= Map("^", "Ctrl+", "!", "Alt+", "+", "Shift+", "#", "Win+")[SubStr(key, 1, 1)]
        key := SubStr(key, 2)
    }
    return name (StrLen(key) = 1 ? StrUpper(key) : key)
}

; ---------- Icon near the clock ----------
BuildTray() {
    A_IconTip := APP_NAME " (Ctrl+Alt+M)"
    A_TrayMenu.Delete()
    A_TrayMenu.Add("Open", (*) => ShowWindow())
    A_TrayMenu.Add("Pause shortcuts", (*) => TogglePause())
    A_TrayMenu.Add("Check for updates", (*) => CheckForUpdates(true))
    A_TrayMenu.Add()
    A_TrayMenu.Add("Quit", (*) => QuitApp())
    A_TrayMenu.Default := "Open"
    A_IconHidden := false
}

TogglePause() {
    global Paused := !Paused
    if Paused
        A_TrayMenu.Check("Pause shortcuts")
    else
        A_TrayMenu.Uncheck("Pause shortcuts")
    Suspend(Paused || DialogOpen)
}

QuitApp() {
    if MsgBox("Your shortcuts will stop working until you open " APP_NAME " again or restart the PC.`n`nQuit?",
        APP_NAME, "YesNo Icon? Default2") != "Yes"
        return
    FileAppend("", STOP_FILE)
    ExitApp
}

; ---------- Main window ----------
BuildWindow() {
    global MainGui, List
    MainGui := Gui(, APP_NAME)
    MainGui.SetFont("s10", "Segoe UI")
    MainGui.Add("Text", , "Press the keys, and the text is typed for you.")
    List := MainGui.Add("ListView", "w520 r9 -Multi Grid", ["Keys", "Types this", "Then Enter"])
    List.OnEvent("DoubleClick", (ctrl, row) => row ? EditShortcut(row) : 0)
    MainGui.Add("Button", "w100 Section", "Add").OnEvent("Click", (*) => EditShortcut(0))
    MainGui.Add("Button", "w100 ys", "Change").OnEvent("Click", (*) => WithSelected(EditShortcut))
    MainGui.Add("Button", "w100 ys", "Delete").OnEvent("Click", (*) => WithSelected(DeleteShortcut))
    box1 := MainGui.Add("Checkbox", "xm y+16", "Insert key takes a screenshot (Print Screen)")
    box1.Value := InsertIsPrintScreen
    box1.OnEvent("Click", (ctrl, *) => SetOption("InsertIsPrintScreen", ctrl.Value))
    box2 := MainGui.Add("Checkbox", "xm", "Tapping left Alt alone types `"Hello`" and presses Enter")
    box2.Value := AltTapHello
    box2.OnEvent("Click", (ctrl, *) => SetOption("AltTapHello", ctrl.Value))
    box3 := MainGui.Add("Checkbox", "xm", "Install updates automatically (this is version " VERSION ")")
    box3.Value := AutoUpdate
    box3.OnEvent("Click", (ctrl, *) => SetOption("AutoUpdate", ctrl.Value))
    MainGui.SetFont("s9 c666666")
    MainGui.Add("Text", "xm y+14", "Closing this window keeps the shortcuts working. Open it again with Ctrl+Alt+M.")
    RefreshList()
}

SetOption(name, value) {
    global InsertIsPrintScreen, AltTapHello, AutoUpdate
    if name = "InsertIsPrintScreen"
        InsertIsPrintScreen := !!value
    else if name = "AltTapHello"
        AltTapHello := !!value
    else
        AutoUpdate := !!value
    SaveSettings()
}

ShowWindow() {
    MainGui.Show()
    WinActivate(MainGui)
}

RefreshList() {
    List.Delete()
    for item in Shortcuts
        List.Add(, NiceKey(item.key), StrReplace(item.text, "`n", " / "), item.enter ? "Yes" : "")
    List.ModifyCol(1, 130)
    List.ModifyCol(2, 290)
    List.ModifyCol(3, 80)
}

WithSelected(action) {
    row := List.GetNext()
    if row
        action(row)
    else
        MsgBox("Click a shortcut in the list first.", APP_NAME, "Iconi Owner" MainGui.Hwnd)
}

DeleteShortcut(row) {
    if MsgBox("Delete " NiceKey(Shortcuts[row].key) "?", APP_NAME, "YesNo Icon? Owner" MainGui.Hwnd) != "Yes"
        return
    Shortcuts.RemoveAt(row)
    Commit()
}

Commit() {
    SaveSettings()
    ApplyShortcuts()
    RefreshList()
}

; ---------- Add / Change window ----------
EditShortcut(row) {
    global DialogOpen := true
    Suspend(true)        ; so pressing a used shortcut here does not type its text
    MainGui.Opt("+Disabled")
    item := row ? Shortcuts[row] : {key: "", text: "", enter: false}
    dlg := Gui("+Owner" MainGui.Hwnd, row ? "Change shortcut" : "Add shortcut")
    dlg.SetFont("s10", "Segoe UI")
    dlg.Add("Text", , "1. Click here and press the keys, for example Ctrl+J:")
    keyBox := dlg.Add("Hotkey", "w380", item.key)
    dlg.Add("Text", "y+14", "2. Text to type:")
    textBox := dlg.Add("Edit", "w380 r5 WantReturn", StrReplace(item.text, "`n", "`r`n"))
    enterBox := dlg.Add("Checkbox", , "Press Enter after the text")
    enterBox.Value := item.enter
    dlg.Add("Button", "w100 Section y+14 Default", "Save").OnEvent("Click", Save)
    dlg.Add("Button", "w100 ys", "Cancel").OnEvent("Click", CloseDialog)
    dlg.OnEvent("Close", CloseDialog)
    dlg.OnEvent("Escape", CloseDialog)
    dlg.Show()

    Save(*) {
        key := keyBox.Value
        text := StrReplace(textBox.Value, "`r`n", "`n")
        problem := CheckKey(key, row)
        if problem = "" && text = ""
            problem := "Write the text you want it to type."
        if problem != "" {
            MsgBox(problem, APP_NAME, "Icon! Owner" dlg.Hwnd)
            return
        }
        if key != item.key && RegExMatch(key, "i)^\^[acfnopstvwxyz]$")
            && MsgBox(NiceKey(key) " is already used by most programs (copy, paste, save and so on). It will stop doing that.`n`nUse it anyway?",
                APP_NAME, "YesNo Icon! Default2 Owner" dlg.Hwnd) != "Yes"
            return
        changed := {key: key, text: text, enter: !!enterBox.Value}
        if row
            Shortcuts[row] := changed
        else
            Shortcuts.Push(changed)
        CloseDialog()
        Commit()
    }

    CloseDialog(*) {
        global DialogOpen := false
        MainGui.Opt("-Disabled")
        dlg.Destroy()
        Suspend(Paused)
        WinActivate(MainGui)
    }
}

CheckKey(key, row) {
    if key = ""
        return "Click the first box and press the keys you want."
    if !RegExMatch(key, "[\^!]") && !RegExMatch(key, "i)^\+?F\d+$")
        return "Use Ctrl or Alt together with another key, or an F key. Otherwise you could not type that key normally."
    if key = MENU_KEY
        return "Ctrl+Alt+M opens this app. Please choose other keys."
    for other in Shortcuts
        if A_Index != row && other.key = key
            return NiceKey(key) " is already in your list."
    return ""
}

; ---------- Automatic updates ----------
; Looks at GitHub for a higher VERSION, checks the file, swaps it in and restarts.
CheckForUpdates(byHand := false) {
    static busy := false
    if busy || (!byHand && !AutoUpdate)
        return
    ; Never restart while the user has the window open.
    if !byHand && (DialogOpen || DllCall("IsWindowVisible", "Ptr", MainGui.Hwnd)) {
        SetTimer(CheckForUpdates, -UPDATE_RETRY)
        return
    }
    busy := true
    result := ""
    newFile := A_ScriptDir "\HotkeyApp.new"
    try {
        Download("*0 " UPDATE_URL, newFile)
        code := FileRead(newFile, "UTF-8")
        if !RegExMatch(code, 'm)^VERSION := "([\d.]+)"', &found) || !InStr(code, "`n; END OF " "HOTKEY APP")
            throw Error("The downloaded file is not complete.")
        if VerCompare(found[1], VERSION) <= 0
            result := "You have the newest version (" VERSION ")."
        else if RunWait('"' A_AhkPath '" /ErrorStdOut /validate "' newFile '"', , "Hide") != 0
            throw Error("The new version has a mistake in it, so it was not installed.")
        else if DialogOpen
            result := "Finish adding your shortcut first, then try again."
        else {
            FileCopy(A_ScriptFullPath, A_ScriptDir "\HotkeyApp.old", true)
            FileMove(newFile, A_ScriptFullPath, true)
            Suspend(true)
            DllCall("CloseHandle", "Ptr", appMutex)   ; lets the new copy start
            Run('"' A_AhkPath '" "' A_ScriptFullPath '" /updated')
            ExitApp
        }
    } catch as err {
        result := "Could not update: " err.Message
    }
    try FileDelete(newFile)
    busy := false
    SetTimer(CheckForUpdates, -UPDATE_EVERY)
    if byHand
        MsgBox(result, APP_NAME, "Iconi")
}
; END OF HOTKEY APP
