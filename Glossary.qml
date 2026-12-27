import QtQuick
import Quickshell
import Quickshell.Io
import "Store.js" as Store

// Terms that always translate the same way, in
// ~/.local/share/rias-translate/glossary.json. DeepL keeps a copy as one
// glossary with both directions; scripts/deepl.py uploads it a moment after
// each change made here.
Item {
  id: root

  property string path: Quickshell.env("HOME") + "/.local/share/rias-translate/glossary.json"
  property var entries: []
  property string deeplId: ""
  // "", "syncing", "synced" or an error code from deepl.py.
  property string status: ""

  // The DeepL glossary to send with this text, when one of its terms is in it.
  function idFor(text, target) {
    if (!deeplId || !text) return ""
    var side = target === "tr" ? "en" : "tr"
    for (var i = 0; i < entries.length; i++)
      if (Store.mentions(text, entries[i][side])) return deeplId
    return ""
  }

  function change(edit) {
    file.reload()
    var current = Store.glossary(file.text())
    if (!current) return false
    var updated = edit(current.entries)
    if (!updated) return false
    entries = updated
    var data = JSON.parse(file.text() || "{}")
    data.version = 1
    data.entries = updated
    file.setText(JSON.stringify(data, null, 1) + "\n")
    status = ""
    upload.restart()
    return true
  }

  function add(en, tr) {
    var a = Store.term(en), b = Store.term(tr)
    if (!a || !b) return false
    return change(function(list) {
      return list.filter(function(e) { return e.en.toLocaleLowerCase() !== a.toLocaleLowerCase() })
        .concat([{ en: a, tr: b }])
    })
  }

  function remove(en) {
    return change(function(list) { return list.filter(function(e) { return e.en !== en }) })
  }

  // DeepL refused the glossary id: upload again, at most every ten minutes.
  property real healedAt: 0
  function heal() {
    if (Date.now() - healedAt < 600000 || !entries.length) return
    healedAt = Date.now()
    sync()
  }

  function sync() {
    if (syncer.running) { upload.restart(); return }
    status = "syncing"
    syncer.running = true
  }

  // Wait for a few edits in a row before uploading.
  Timer { id: upload; interval: 1500; onTriggered: root.sync() }

  Process {
    id: syncer
    command: ["python3", Qt.resolvedUrl("scripts/deepl.py").toString().replace("file://", ""), "glossary-sync"]
    stdout: StdioCollector {
      onStreamFinished: {
        var out = null
        try { out = JSON.parse(text) } catch (e) { }
        root.status = out && out.ok ? "synced" : (out && out.error) || "failed"
        file.reload()
      }
    }
  }

  FileView {
    id: file
    path: root.path
    blockAllReads: true
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var data = Store.glossary(text())
      if (!data) return
      root.entries = data.entries
      root.deeplId = data.deeplId
    }
  }
}
