import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The card beside selected text. `omarchy-shell rias.translate selection`
// opens it, from the Omapop button or a hotkey.
Item {
  id: root

  // Injected by the shell's service loader.
  property var shell: null
  property var manifest: null

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }
  Prefs { id: prefs }
  History { id: history; paused: !prefs.history }
  Glossary { id: glossary }
  Translator { id: engine; history: history; glossary: glossary; prefs: prefs }
  WordBook { id: wordBook }
  Speaker { id: voice }

  IpcHandler {
    target: "rias.translate"
    function selection(): string { root.translateSelection(); return "ok" }
    // A JSON string, from the browser extension.
    function text(json: string): string {
      var value
      try { value = JSON.parse(json) } catch (e) { return "bad json" }
      if (typeof value !== "string" || !value.trim()) return "no text"
      root.translateText(value)
      return "ok"
    }
    function screen(): string { if (!ocr.running) { card.shown = false; ocr.running = true } return "ok" }
    function replace(): string { root.replaceSelection(); return "ok" }
    function speak(): string { voice.toggle(tools.english); return tools.english ? "ok" : "no english" }
    function save(): string { return tools.entry && wordBook.add(tools.entry) ? "ok" : "nothing to save" }
    function hide(): string { card.shown = false; return "ok" }
    function status(): string {
      return JSON.stringify({ shown: card.shown, busy: engine.busy, failure: engine.failure, notice: engine.notice,
        engine: engine.result ? engine.result.engine : "",
        source: engine.shownSource, target: engine.shownTarget,
        text: engine.result ? engine.result.text : "" })
    }
  }

  function translateSelection() {
    if (reader.running) return
    reader.given = ""
    reader.running = true
  }

  function translateText(value) {
    if (reader.running) return
    reader.given = value
    reader.running = true
  }

  function show(at, source) {
    var xy = at.split(",").map(Number)
    engine.reset()
    voice.stop()
    fromScreen = source === "screen"
    card.present(xy[0] || 0, xy[1] || 0)
  }

  function showFailure(at, reason) {
    show(at, "")
    engine.failure = reason
  }

  property bool fromScreen: false

  // Reads a picked screen area.
  Process {
    id: ocr
    command: [root.script("ocr.sh")]
    stdout: StdioCollector { id: ocrText }
    onExited: function(code) {
      if (code === 3) return
      var text = ocrText.text, cut = text.indexOf("\n")
      var found = cut < 0 ? "" : text.slice(cut + 1).trim()
      if (!/[A-Za-z]{2}/.test(found)) return root.showFailure(cut < 0 ? "" : text.slice(0, cut), "unreadable")
      root.show(text.slice(0, cut), "screen")
      engine.translate(found)
    }
  }

  function script(name) { return Qt.resolvedUrl("scripts/" + name).toString().replace("file://", "") }

  // Writes the English translation over the selected text.
  Translator {
    id: writer
    dictionary: false
    history: history
    glossary: glossary
    prefs: prefs
    onSettled: {
      if (!result) return root.giveUp(failure)
      if (result.text === sourceText) return root.giveUp("english")
      paster.command = [root.script("replace.sh"), "paste", copier.window, copier.lead + result.text + copier.tail]
      paster.running = true
    }
  }

  function replaceSelection() {
    if (copier.running || writer.busy || paster.running) return
    card.shown = false
    copier.running = true
  }

  function giveUp(reason) {
    Quickshell.execDetached([script("replace.sh"), "restore"])
    showFailure(copier.pointer, reason)
  }

  Process {
    id: copier
    property string pointer: ""
    property string window: ""
    property string lead: ""
    property string tail: ""
    command: [root.script("replace.sh"), "copy"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = text.split("\n")
        copier.pointer = parts[0] || ""
        copier.window = parts[1] || ""
        var chosen = parts.slice(2).join("\n")
        if (!chosen.trim()) return root.giveUp("empty")
        // Cutting a long text short would delete the rest of it.
        if (chosen.trim().length > writer.maxChars) return root.giveUp("long")
        copier.lead = chosen.match(/^\s*/)[0]
        copier.tail = chosen.match(/\s*$/)[0]
        writer.reset()
        writer.wantedTarget = "en"
        writer.translate(chosen)
      }
    }
  }

  Process {
    id: paster
    onExited: function(code) { if (code === 4) root.showFailure(copier.pointer, "moved") }
  }

  // Prints the pointer as "x, y", then the selection unless the text was given.
  Process {
    id: reader
    property string given: ""
    command: ["/bin/sh", "-c", given ? "hyprctl cursorpos" : "hyprctl cursorpos; timeout 2 wl-paste --primary --no-newline --type text 2>/dev/null | head -c 40000"]
    stdout: StdioCollector {
      onStreamFinished: {
        var cut = text.indexOf("\n")
        root.show(text.slice(0, cut), "")
        engine.translate(reader.given || text.slice(cut + 1))
        if (!engine.sourceText) engine.failure = "empty"
      }
    }
  }

  PanelWindow {
    id: card

    property bool shown: false
    property real pointerX: 0
    property real pointerY: 0
    property bool above: true
    readonly property real screenW: screen ? screen.width : 0
    readonly property real screenH: screen ? screen.height : 0
    readonly property int gap: Style.space(14)
    readonly property int pad: Style.spacing.popupPadding
    readonly property real room: (above ? pointerY : screenH - pointerY) - gap * 2

    function present(x, y) {
      var screens = Quickshell.screens
      for (var i = 0; i < screens.length; i++) {
        var s = screens[i]
        if (x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height) {
          if (screen !== s) screen = s
          pointerX = x - s.x
          pointerY = y - s.y
          break
        }
      }
      // Above leaves the selected line readable; below only when there is no room.
      above = pointerY > Math.min(Style.space(360), screenH / 2)
      scroller.contentY = 0
      shown = true
    }

    onShownChanged: if (!shown) voice.stop()
    visible: shown || surface.opacity > 0
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "rias-translate"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region { item: card.shown ? surface : null }

    anchors { left: true; top: !card.above; bottom: card.above }
    margins {
      left: Math.max(gap, Math.min(screenW - implicitWidth - gap, pointerX - implicitWidth / 2))
      top: above ? 0 : pointerY + gap
      bottom: above ? screenH - pointerY + gap : 0
    }
    implicitWidth: Style.space(360)
    implicitHeight: Math.max(1, Math.min(body.implicitHeight + pad * 2, room, Style.space(460)))

    // A click anywhere else closes the card.
    HyprlandFocusGrab {
      active: card.shown
      windows: [card]
      onCleared: card.shown = false
    }

    BorderSurface {
      id: surface
      anchors.fill: parent
      color: Qt.alpha(Commons.Color.popups.background, Math.max(0.9, Commons.Color.popups.background.a))
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      focus: true
      Keys.onEscapePressed: card.shown = false

      opacity: card.shown ? 1 : 0
      scale: card.shown ? 1 : 0.97
      transformOrigin: card.above ? Item.Bottom : Item.Top
      Behavior on opacity { NumberAnimation { duration: Style.duration(card.shown ? 160 : 110); easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

      Flickable {
        id: scroller
        anchors.fill: parent
        anchors.margins: card.pad
        contentHeight: body.implicitHeight
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        WheelScroll { flickable: scroller }

        Column {
          id: body
          width: scroller.width
          spacing: Style.space(10)
          ResultView { width: parent.width; translator: engine; strings: catalog; showSource: root.fromScreen }
          Toolbar { id: tools; width: parent.width; translator: engine; strings: catalog; book: wordBook; speaker: voice; visible: engine.failure === "" }
        }
      }
    }
  }
}
