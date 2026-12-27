import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Words.js" as Words

// Language direction on the left, actions on the right.
Item {
  id: root

  required property var translator
  required property var strings
  required property var book
  required property var speaker
  readonly property var entry: Words.entry(translator.sourceText, translator.result)
  readonly property bool saved: book.has(entry)
  readonly property string english: !translator.result ? "" : translator.result.source === "en" ? translator.sourceText
    : translator.result.target === "en" ? translator.result.text : ""
  property bool clearable: false
  property bool copied: false
  signal cleared()

  implicitHeight: direction.implicitHeight

  function copy() {
    if (!translator.result) return
    Quickshell.clipboardText = translator.result.text
    copied = true
    copiedTimer.restart()
  }

  Timer { id: copiedTimer; interval: 1400; onTriggered: root.copied = false }

  Button {
    id: direction
    anchors.left: parent.left
    foreground: Commons.Color.popups.text
    bordered: true
    fontSize: Style.font.bodySmall
    text: (root.translator.shownSource.toUpperCase() || (root.translator.shownTarget === "tr" ? "EN" : "TR"))
      + "  \u{F0054}  " + root.translator.shownTarget.toUpperCase()
    onClicked: root.translator.flip()
  }

  Text {
    anchors.left: direction.right
    anchors.leftMargin: Style.space(10)
    anchors.verticalCenter: direction.verticalCenter
    textFormat: Text.PlainText
    text: !root.translator.result ? "" : root.translator.result.engine
      + (root.translator.result.glossary ? "  ·  " + root.strings.t("notice.glossary") : "")
    color: Commons.Color.popups.text
    opacity: 0.6
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }

  Row {
    anchors.right: parent.right
    spacing: Style.space(6)
    Button {
      visible: root.clearable && root.translator.sourceText !== ""
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      text: root.strings.t("clear")
      onClicked: root.cleared()
    }
    Button {
      visible: root.english !== ""
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      text: root.speaker.speaking ? "\u{F04DB}" : "\u{F057E}"
      tooltipText: root.strings.t(root.speaker.speaking ? "stop" : "listen")
      onClicked: root.speaker.toggle(root.english)
    }
    Button {
      visible: !!root.entry
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      text: root.strings.t(root.saved ? "saved" : "save")
      onClicked: root.saved ? root.book.remove(root.entry.word) : root.book.add(root.entry)
    }
    Button {
      visible: !!root.translator.result
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      text: root.strings.t(root.copied ? "copied" : "copy")
      onClicked: root.copy()
    }
  }
}
