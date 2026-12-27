import QtQuick
import Quickshell
import Quickshell.Io

// Reads English aloud with the local Piper voice.
Item {
  id: root
  readonly property alias speaking: voice.running
  property string next: ""

  function toggle(text) {
    if (voice.running) { voice.running = false; return }
    say(text)
  }

  function say(text) {
    var clean = String(text || "").trim().slice(0, 1500)
    if (!clean) return
    if (voice.running) { next = clean; voice.running = false; return }
    voice.command = [Qt.resolvedUrl("scripts/speak.sh").toString().replace("file://", ""), clean]
    voice.running = true
  }

  function stop() { next = ""; voice.running = false }

  Process {
    id: voice
    onExited: {
      var text = root.next
      root.next = ""
      if (text) Qt.callLater(root.say, text)
    }
  }
}
