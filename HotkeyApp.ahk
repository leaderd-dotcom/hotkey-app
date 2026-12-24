; Hotkey App - all shortcuts in one place.
; Open the window with Ctrl+Alt+M, or double-click the green H icon near the clock.
; Your shortcuts are saved in HotkeyApp.ini, next to this file.
#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, StdOut   ; a warning box would block an update
#NoTrayIcon
Persistent

APP_NAME := "Hotkey App"
VERSION := "1.2.1"   ; raise this for every upload, or nobody gets the update
UPDATE_URL := "https://raw.githubusercontent.com/leaderd-dotcom/hotkey-app/main/HotkeyApp.ahk"
UPDATE_EVERY := 4 * 60 * 60 * 1000   ; 4 hours
UPDATE_RETRY := 10 * 60 * 1000       ; 10 minutes, when the app was in use
MENU_KEY := "^!m"
INI_FILE := A_ScriptDir "\HotkeyApp.ini"
STOP_FILE := A_ScriptDir "\HotkeyApp.stopped"   ; exists after the user chose Quit
SHOW_MSG := DllCall("RegisterWindowMessage", "Str", "HotkeyApp_ShowWindow", "UInt")

; "/auto" = started by the every-5-minutes check, not by a person.
startedByCheck := HasArg("/auto")
if startedByCheck && FileExist(STOP_FILE)
    ExitApp

; Only one copy may run. A second start just opens the first one's window.
appMutex := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", "HotkeyApp_OneCopy", "Ptr")
if A_LastError = 183 {
    if !startedByCheck
        PostMessage(SHOW_MSG, 0, 0, , "ahk_id 0xFFFF")
    ExitApp
}
try FileDelete(STOP_FILE)

Shortcuts := []          ; each one: {key, text, enter, separate}
ActiveKeys := []         ; keys currently switched on
InsertIsPrintScreen := true
AltTapHello := false
AutoUpdate := true
Paused := false
DialogOpen := false

AltDown := false         ; left Alt is being held
AltClean := false        ; ...and nothing else was used with it
AltTime := 0

try {
    LoadSettings()
    BuildWindow()
    OnMessage(SHOW_MSG, (*) => ShowWindow())
    Hotkey(HotkeyName(MENU_KEY), (*) => ShowWindow(), "S")   ; "S" = works even while paused
    ApplyShortcuts()
    BuildTray()
    if HasArg("/paused")
        TogglePause()
} catch as err {
    ; Leave completely, so a broken copy never blocks the next start.
    if !startedByCheck && !HasArg("/updated")
        MsgBox(APP_NAME " could not start.`n`n" err.Message, APP_NAME, "Icon!")
    ExitApp
}
SetTimer(CheckForUpdates, -30000)
if HasArg("/updated") {
    TellOldCopy()
    TrayTip("Updated to version " VERSION, APP_NAME)
}

HasArg(name) {
    for arg in A_Args
        if arg = name
            return true
    return false
}

; ---------- The two special keys ----------
#HotIf InsertIsPrintScreen
Insert::Send "{PrintScreen}"      ; Shift+Insert and Ctrl+Insert keep working
#HotIf AltTapHello
~*LAlt:: {
    global AltDown, AltClean, AltTime
    if AltDown                    ; the key is only repeating
        return
    AltDown := true
    AltTime := A_TickCount
    AltClean := !(GetKeyState("Shift") || GetKeyState("Ctrl") || GetKeyState("LWin") || GetKeyState("RWin")
        || GetKeyState("LButton") || GetKeyState("RButton") || GetKeyState("MButton"))
    ; An unused key hides the Alt tap from the window. Otherwise its menu opens and eats the "H".
    if AltClean
        Send "{Blind}{vkE8}"
}
~*LAlt Up:: {
    global AltDown := false
    if AltClean && A_PriorKey = "LAlt" && A_TickCount - AltTime < 500
        Send "Hello{Enter}"
}
#HotIf AltTapHello && AltDown
~*LButton::
~*RButton::
~*MButton::
~*XButton1::
~*XButton2::
~*WheelUp::
~*WheelDown:: {
    global AltClean := false
}
#HotIf

; ---------- Saving and loading ----------
LoadSettings() {
    global InsertIsPrintScreen, AltTapHello, AutoUpdate
    if !FileExist(INI_FILE) {
        Shortcuts.Push({key: "^h", text: "Hello sir", enter: false, separate: false})
        TrySave()
        return
    }
    data := Map(), section := ""
    Loop Parse FileRead(INI_FILE, "UTF-8"), "`n", "`r" {
        if RegExMatch(A_LoopField, "^\[(Settings|Shortcut\d+)\]\s*$", &m)
            data[section := m[1]] := Map()
        else if section != "" && (pos := InStr(A_LoopField, "="))
            data[section][Trim(SubStr(A_LoopField, 1, pos - 1))] := Trim(SubStr(A_LoopField, pos + 1))
    }
    if !data.Has("Settings") {
        FileCopy(INI_FILE, INI_FILE ".damaged", true)   ; keep it, in case it can be repaired
        data["Settings"] := Map()
    }
    settings := data["Settings"]
    InsertIsPrintScreen := settings.Get("InsertIsPrintScreen", "1") = "1"
    AltTapHello := settings.Get("AltTapHello", "0") = "1"
    AutoUpdate := settings.Get("AutoUpdate", "1") = "1"
    repaired := false
    while data.Has("Shortcut" A_Index) {
        saved := data["Shortcut" A_Index]
        old := saved.Get("Key", "")
        if old = ""
            continue
        key := FixKey(old)
        repaired := repaired || key != old
        Shortcuts.Push({key: key, text: Decode(saved.Get("Text", "[]")), enter: saved.Get("Enter", "0") = "1",
            separate: saved.Get("Separate", "0") = "1"})
    }
    if repaired
        TrySave()
}

TrySave() {
    try {
        SaveSettings()
    } catch as err {
        MsgBox("Your change works now, but it could not be saved, so it will be lost when the app closes.`n`n" err.Message,
            APP_NAME, "Icon!")
    }
}

SaveSettings() {
    ; Write a new file first, then swap it in, so a crash cannot lose the old one.
    out := "[Settings]`r`nInsertIsPrintScreen=" (InsertIsPrintScreen ? 1 : 0)
        . "`r`nAltTapHello=" (AltTapHello ? 1 : 0) "`r`nAutoUpdate=" (AutoUpdate ? 1 : 0) "`r`nCount=" Shortcuts.Length "`r`n"
    for item in Shortcuts
        out .= "[Shortcut" A_Index "]`r`nKey=" item.key "`r`nText=" Encode(item.text)
            . "`r`nEnter=" (item.enter ? 1 : 0) "`r`nSeparate=" (item.separate ? 1 : 0) "`r`n"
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

; ---------- Key names ----------
; Keys are saved as ^ ! + (Ctrl Alt Shift) and then a-z, 0-9, a name like F9, or a code
; like vkBA. Letters of other keyboard languages are never saved: "Ctrl+Л" only works
; while the keyboard is Russian, but it is the same key as Ctrl+K.
SplitKey(key) {
    RegExMatch(key, "^([\^!+#]*)(.+)$", &m)
    return {mods: m ? m[1] : "", main: m ? m[2] : ""}
}

KeyFromCode(vk, fallback) {
    if (vk >= 0x30 && vk <= 0x39) || (vk >= 0x41 && vk <= 0x5A)
        return StrLower(Chr(vk))
    if (vk >= 0xBA && vk <= 0xC0) || (vk >= 0xDB && vk <= 0xDF) || vk = 0xE2
        return Format("vk{:X}", vk)
    return fallback
}

; Repairs keys saved by older versions.
FixKey(key) {
    part := SplitKey(key)
    if StrLen(part.main) != 1 || RegExMatch(part.main, "i)^[a-z0-9]$")
        return key
    count := DllCall("GetKeyboardLayoutList", "Int", 0, "Ptr", 0)
    layouts := Buffer(A_PtrSize * Max(count, 1), 0)
    DllCall("GetKeyboardLayoutList", "Int", count, "Ptr", layouts)
    Loop count {
        scan := DllCall("VkKeyScanExW", "UShort", Ord(part.main), "Ptr", NumGet(layouts, (A_Index - 1) * A_PtrSize, "Ptr"), "Short")
        if scan != -1 && !(scan >> 8)
            return part.mods KeyFromCode(scan & 0xFF, part.main)
    }
    return key
}

; Reads the keys pressed in the Add window, by key code and not by letter.
ReadKeyBox(box) {
    code := SendMessage(0x402, 0, 0, box)    ; HKM_GETHOTKEY
    if !(code & 0xFF)
        return ""
    held := code >> 8
    return (held & 2 ? "^" : "") (held & 4 ? "!" : "") (held & 1 ? "+" : "")
        . KeyFromCode(code & 0xFF, SplitKey(box.Value).main)
}

FillKeyBox(box, key) {
    part := SplitKey(key)
    vk := RegExMatch(part.main, "i)^vk([0-9A-F]+)$", &m) ? Integer("0x" m[1])
        : StrLen(part.main) = 1 ? Ord(StrUpper(part.main)) : 0
    if vk {
        held := (InStr(part.mods, "+") ? 1 : 0) | (InStr(part.mods, "^") ? 2 : 0) | (InStr(part.mods, "!") ? 4 : 0)
        SendMessage(0x401, held << 8 | vk, 0, box)    ; HKM_SETHOTKEY
    } else if key != ""
        box.Value := key
}

; The name given to Windows: letters as key codes, so any keyboard language works.
HotkeyName(key) {
    part := SplitKey(key)
    return part.mods BaseCode(part.main)
}

BaseCode(base) => RegExMatch(base, "i)^[a-z0-9]$") ? Format("vk{:X}", Ord(StrUpper(base))) : base

NiceKey(key) {
    static signs := Map("vkBA", ";", "vkBB", "=", "vkBC", ",", "vkBD", "-", "vkBE", ".", "vkBF", "/",
        "vkC0", "``", "vkDB", "[", "vkDC", "\", "vkDD", "]", "vkDE", "'")
    part := SplitKey(key)
    name := ""
    Loop Parse part.mods
        name .= Map("^", "Ctrl+", "!", "Alt+", "+", "Shift+", "#", "Win+")[A_LoopField]
    base := signs.Get(part.main, part.main)
    return name (StrLen(base) = 1 ? StrUpper(base) : base)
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
            name := HotkeyName(item.key)
            Hotkey(name, MakeTyper(item), "On")
            ActiveKeys.Push(name)
        } catch {
            failed .= "`n" NiceKey(item.key)
        }
    }
    if failed != ""
        TrayTip("These shortcuts could not be switched on:" failed, APP_NAME)
}

MakeTyper(item) => (*) => TypeText(item)

TypeText(item) {
    ; Type after the key is let go. A held key would repeat and mix extra letters into the text.
    base := BaseCode(SplitKey(item.key).main)
    WaitForRelease(base, 3000)
    ; Ctrl still held could turn Enter into Ctrl+Enter, which many chats do not send.
    for name in ["Ctrl", "Alt", "Shift"]
        WaitForRelease(name, 1000)
    lines := StrSplit(item.text, "`n")
    if item.separate {
        ; Every line is its own message. Empty lines are left out.
        first := true
        for line in lines {
            if Trim(line) = ""
                continue
            if !first {
                PressEnter(before)
                Sleep 200          ; time for the chat to send it and empty its box
            }
            SendText line
            first := false
            before := line
        }
    } else {
        ; Shift+Enter starts a new line in a chat without sending the message.
        for line in lines {
            if A_Index > 1
                Send "+{Enter}"
            SendText line
        }
    }
    if item.enter
        PressEnter(RTrim(item.text, "`n"))
    WaitForRelease(base, 10000)
}

PressEnter(text) {
    ; After a word like #B930 or @name, chats show a list of suggestions, and Enter would
    ; pick from the list and not send. A space closes the list.
    if RegExMatch(text, "(^|\s)[#@:/]\S*$")
        SendText " "
    Sleep 120              ; time for the chat to take in the text
    Send "{Enter}"
}

WaitForRelease(key, longest) {
    start := A_TickCount
    while (GetKeyState(key) || GetKeyState(key, "P")) && A_TickCount - start < longest
        Sleep 10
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
    try FileAppend("", STOP_FILE)
    ExitApp
}

; ---------- Main window ----------
BuildWindow() {
    global MainGui, List
    MainGui := Gui(, APP_NAME)
    MainGui.SetFont("s10", "Segoe UI")
    MainGui.Add("Text", , "Press the keys, and the text is typed for you.")
    List := MainGui.Add("ListView", "w520 r9 -Multi Grid", ["Keys", "Types this", "Several lines", "Then Enter"])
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
    if name = "AutoUpdate" && AutoUpdate
        SetTimer(CheckForUpdates, -1000)
    TrySave()
}

ShowWindow() {
    MainGui.Show()
    WinActivate(MainGui)
}

RefreshList() {
    List.Delete()
    for item in Shortcuts
        List.Add(, NiceKey(item.key), StrReplace(item.text, "`n", " / "),
            !InStr(item.text, "`n") ? "" : item.separate ? "Separate" : "One message", item.enter ? "Yes" : "")
    List.ModifyCol(1, 110)
    List.ModifyCol(2, 220)
    List.ModifyCol(3, 100)
    List.ModifyCol(4, 80)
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
    ApplyShortcuts()
    RefreshList()
    TrySave()
}

; ---------- Add / Change window ----------
EditShortcut(row) {
    global DialogOpen := true
    Suspend(true)        ; so pressing a used shortcut here does not type its text
    MainGui.Opt("+Disabled")
    item := row ? Shortcuts[row] : {key: "", text: "", enter: false, separate: false}
    dlg := Gui("+Owner" MainGui.Hwnd, row ? "Change shortcut" : "Add shortcut")
    dlg.SetFont("s10", "Segoe UI")
    dlg.Add("Text", , "1. Click here and press the keys, for example Ctrl+J:")
    keyBox := dlg.Add("Hotkey", "w380")
    FillKeyBox(keyBox, item.key)
    dlg.Add("Text", "y+14", "2. Text to type:")
    textBox := dlg.Add("Edit", "w380 r5 WantReturn", StrReplace(item.text, "`n", "`r`n"))
    dlg.Add("Text", "y+14", "3. If the text has several lines, send them as:")
    oneBox := dlg.Add("Radio", , "One message")
    separateBox := dlg.Add("Radio", , "Separate messages, one for each line")
    (item.separate ? separateBox : oneBox).Value := 1
    enterBox := dlg.Add("Checkbox", "y+14", "Press Enter after the text (sends the last message)")
    enterBox.Value := item.enter
    dlg.Add("Button", "w100 Section y+14 Default", "Save").OnEvent("Click", Save)
    dlg.Add("Button", "w100 ys", "Cancel").OnEvent("Click", CloseDialog)
    dlg.OnEvent("Close", CloseDialog)
    dlg.OnEvent("Escape", CloseDialog)
    dlg.Show()

    Save(*) {
        key := ReadKeyBox(keyBox)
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
        changed := {key: key, text: text, enter: !!enterBox.Value, separate: !!separateBox.Value}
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
    static busy := false, badVersion := ""
    if busy
        return
    if !byHand && !AutoUpdate {
        SetTimer(CheckForUpdates, -UPDATE_EVERY)
        return
    }
    ; Never restart while the app is being used or paused.
    if !byHand && InUse() {
        SetTimer(CheckForUpdates, -UPDATE_RETRY)
        return
    }
    busy := true
    result := "", next := UPDATE_EVERY
    newFile := A_ScriptDir "\HotkeyApp.new"
    try {
        Download("*0 " UPDATE_URL, newFile)
        code := FileRead(newFile, "UTF-8")
        if !RegExMatch(code, 'm)^VERSION := "([\d.]+)"', &found) || !InStr(code, "`n; END OF " "HOTKEY APP")
            throw Error("The downloaded file is not complete.")
        if VerCompare(found[1], VERSION) <= 0
            result := "You have the newest version (" VERSION ")."
        else if !byHand && found[1] = badVersion
            result := "This version did not start last time."
        else if RunWait('"' A_AhkPath '" /ErrorStdOut /validate "' newFile '"', , "Hide") != 0
            throw Error("The new version has a mistake in it, so it was not installed.")
        else if DialogOpen
            result := "Finish adding your shortcut first, then try again."
        else if !byHand && InUse()
            next := UPDATE_RETRY
        else {
            FileCopy(A_ScriptFullPath, A_ScriptDir "\HotkeyApp.old", true)
            FileMove(newFile, A_ScriptFullPath, true)
            if StartNewCopy()
                ExitApp
            ; The new version did not start: go back to this one.
            badVersion := found[1]
            FileCopy(A_ScriptDir "\HotkeyApp.old", A_ScriptFullPath, true)
            throw Error("The new version did not start, so the old one was kept.")
        }
    } catch as err {
        result := "Could not update: " err.Message
    }
    try FileDelete(newFile)
    busy := false
    SetTimer(CheckForUpdates, -next)
    if byHand
        MsgBox(result, APP_NAME, "Iconi")
}

InUse() => Paused || DialogOpen
    || (DllCall("IsWindowVisible", "Ptr", MainGui.Hwnd) && !DllCall("IsIconic", "Ptr", MainGui.Hwnd))

; Starts the updated file and waits until it says it is ready. If not, this copy carries on.
StartNewCopy() {
    global appMutex
    ready := DllCall("CreateEvent", "Ptr", 0, "Int", 1, "Int", 0, "Str", "HotkeyApp_Ready", "Ptr")
    Suspend(true)
    DllCall("CloseHandle", "Ptr", appMutex)   ; lets the new copy start
    ok := false, pid := 0
    try {
        Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptFullPath '" /updated' (Paused ? " /paused" : ""), , , &pid)
        Loop 100 {
            if ok := DllCall("WaitForSingleObject", "Ptr", ready, "UInt", 0) = 0
                break
            if !ProcessExist(pid)
                break
            Sleep 100
        }
    }
    DllCall("CloseHandle", "Ptr", ready)
    if ok
        return true
    if pid && ProcessExist(pid) {
        ProcessClose(pid)
        ProcessWaitClose(pid, 3)
    }
    appMutex := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", "HotkeyApp_OneCopy", "Ptr")
    Suspend(Paused || DialogOpen)
    return false
}

TellOldCopy() {
    ready := DllCall("OpenEvent", "UInt", 2, "Int", 0, "Str", "HotkeyApp_Ready", "Ptr")
    if ready {
        DllCall("SetEvent", "Ptr", ready)
        DllCall("CloseHandle", "Ptr", ready)
    }
}
; END OF HOTKEY APP
