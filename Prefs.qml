import QtQuick
import Quickshell
import Quickshell.Io
import "Store.js" as Store

// ~/.config/rias-translate/settings.json: whether history is kept, and the
// context sent with every DeepL translation.
Item {
  id: root

  property string path: Quickshell.env("HOME") + "/.config/rias-translate/settings.json"
  property bool history: true
  property string context: ""

  function change(edit) {
    file.reload()
    var current = Store.prefs(file.text())
    if (!current) return false
    edit(current)
    history = current.history
    context = current.context
    file.setText(JSON.stringify({ history: current.history, context: current.context }, null, 1) + "\n")
    return true
  }

  function setHistory(on) { return change(function(p) { p.history = on }) }
  function setContext(value) { return change(function(p) { p.context = Store.str(value, 2000).trim() }) }

  FileView {
    id: file
    path: root.path
    blockAllReads: true
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var p = Store.prefs(text())
      if (!p) return
      root.history = p.history
      root.context = p.context
    }
  }
}
