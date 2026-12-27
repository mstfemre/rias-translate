import QtQuick
import Quickshell
import Quickshell.Io
import "Store.js" as Store

// Past translations in ~/.local/share/rias-translate/history.json, newest
// first. Every bar and the card keep a copy; the file keeps them in step.
Item {
  id: root

  property string path: Quickshell.env("HOME") + "/.local/share/rias-translate/history.json"
  property bool paused: false
  property var items: []
  readonly property int cap: 500

  function change(edit) {
    file.reload()
    var current = Store.history(file.text())
    if (!current) return false
    var updated = edit(current)
    if (!updated) return false
    items = updated
    file.setText(JSON.stringify({ version: 1, items: updated }) + "\n")
    return true
  }

  // draft: text typed in the bar, translated at each pause in typing.
  function record(source, value, draft) {
    if (paused || !value || !value.text) return false
    var clean = String(source || "").trim()
    if (!clean) return false
    var now = Date.now()
    var item = {
      id: now + "-" + Math.random().toString(36).slice(2, 7),
      time: now,
      source: clean.slice(0, 5000),
      text: String(value.text).slice(0, 20000),
      from: value.source === "en" || value.source === "tr" ? value.source : "",
      to: value.target === "en" ? "en" : "tr",
      engine: String(value.engine || "")
    }
    return change(function(list) {
      var top = list[0]
      // Typing in the bar translates each pause, so one sentence arrives as
      // drafts that grow or shrink: keep only the latest.
      if (draft && top && top.draft && now - top.time < 120000 && top.to === item.to
          && (item.source.indexOf(top.source) === 0 || top.source.indexOf(item.source) === 0))
        list = list.slice(1)
      if (draft) item.draft = true
      list = list.filter(function(old) { return !(old.source === item.source && old.to === item.to) })
      return [item].concat(list).slice(0, root.cap)
    })
  }

  function remove(id) { return change(function(list) { return list.filter(function(i) { return i.id !== id }) }) }
  function clear() { return change(function() { return [] }) }

  function search(query) {
    var q = String(query || "").trim().toLocaleLowerCase()
    if (!q) return items
    return items.filter(function(i) {
      return i.source.toLocaleLowerCase().indexOf(q) >= 0 || i.text.toLocaleLowerCase().indexOf(q) >= 0
    })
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
      var list = Store.history(text())
      if (list) root.items = list
    }
  }
}
