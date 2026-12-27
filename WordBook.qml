import QtQuick
import Quickshell
import Quickshell.Io
import "Words.js" as Words

// Saved words in ~/.local/share/rias-translate/words.json. The card and each
// bar have their own copy of this item; the file keeps them in step.
Item {
  id: root

  property string path: Quickshell.env("HOME") + "/.local/share/rias-translate/words.json"
  property var words: []
  property real now: Date.now()
  readonly property var due: words.filter(function(w) { return w.due <= root.now })
    .sort(function(a, b) { return a.due - b.due })

  function refresh() { now = Date.now() }

  function has(entry) {
    return !!entry && words.some(function(w) { return w.word.toLowerCase() === entry.word.toLowerCase() })
  }

  // Reads the file again first, so a change made elsewhere isn't lost, and
  // leaves a file it can't read alone.
  function change(edit) {
    file.reload()
    var current = Words.parse(file.text())
    if (!current) return false
    var updated = edit(current)
    words = updated
    file.setText(JSON.stringify({ version: 1, words: updated }, null, 1) + "\n")
    refresh()
    return true
  }

  function add(entry) {
    return change(function(list) {
      return Words.without(list, entry.word).concat([Words.fresh(entry, Date.now())])
    })
  }
  function remove(word) { return change(function(list) { return Words.without(list, word) }) }
  function answer(word, knew) {
    return change(function(list) {
      return list.map(function(w) { return w.word === word ? Words.answered(w, knew, Date.now()) : w })
    })
  }

  Timer { interval: 60000; running: root.words.length > 0; repeat: true; onTriggered: root.refresh() }

  FileView {
    id: file
    path: root.path
    blockAllReads: true
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var list = Words.parse(text())
      if (list) root.words = list
      root.refresh()
    }
  }
}
