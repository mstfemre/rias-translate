import QtQuick
import Quickshell
import Quickshell.Io

// How much of the DeepL plan is used, from /v2/usage. Hidden
// without a key; refreshed when the panel opens and after DeepL translates.
Item {
  id: root

  property string keyPath: Quickshell.env("HOME") + "/.config/rias-translate/deepl.key"
  property real count: 0
  property real limit: 0
  property real fetchedAt: 0
  readonly property bool known: limit > 0
  readonly property real ratio: known ? Math.min(1, count / limit) : 0

  function refresh(force) {
    if (!force && Date.now() - fetchedAt < 15000) return
    keyFile.reload()
    var key = keyFile.text().trim()
    if (!/^[\x21-\x7e]{10,200}$/.test(key)) { limit = 0; return }
    fetchedAt = Date.now()
    var xhr = new XMLHttpRequest()
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      if (xhr.status === 403) { root.limit = 0; return }
      if (xhr.status !== 200) return
      try {
        var data = JSON.parse(xhr.responseText)
        if (typeof data.character_limit === "number" && typeof data.character_count === "number") {
          root.count = data.character_count
          root.limit = data.character_limit
        }
      } catch (e) { }
    }
    xhr.open("GET", (key.endsWith(":fx") ? "https://api-free.deepl.com" : "https://api.deepl.com") + "/v2/usage")
    xhr.setRequestHeader("Authorization", "DeepL-Auth-Key " + key)
    xhr.send()
  }

  // After a translation DeepL takes a moment to count it.
  function bump() { later.restart() }
  Timer { id: later; interval: 2500; onTriggered: root.refresh(true) }

  FileView {
    id: keyFile
    path: root.keyPath
    blockAllReads: true
    printErrors: false
  }
}
