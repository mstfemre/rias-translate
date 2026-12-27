import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Past translations, newest first, with search. A click opens one again on the
// Translate tab without a new request.
Column {
  id: root

  required property var history
  required property var prefs
  required property var strings
  readonly property color ink: Commons.Color.popups.text
  readonly property var shown: history.search(filter.text).slice(0, 150)
  property string copiedId: ""
  property bool confirming: false
  signal picked(var item)
  signal closed()

  spacing: Style.space(10)

  function focusSearch() { filter.forceActiveFocus() }

  function ago(time) {
    var s = Math.max(0, (Date.now() - time) / 1000)
    if (s < 60) return strings.t("ago.now")
    if (s < 3600) return strings.t("ago.minutes").arg(Math.floor(s / 60))
    if (s < 86400) return strings.t("ago.hours").arg(Math.floor(s / 3600))
    if (s < 86400 * 7) return strings.t("ago.days").arg(Math.floor(s / 86400))
    return Qt.formatDate(new Date(time), "d MMM yyyy")
  }

  component Line: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: root.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }
  component Action: Button {
    foreground: root.ink
    fontSize: Style.font.bodySmall
  }

  Timer { id: copiedTimer; interval: 1400; onTriggered: root.copiedId = "" }

  TextField {
    id: filter
    width: root.width
    foreground: root.ink
    placeholderText: root.strings.t("history.search")
    font.pixelSize: Style.font.bodySmall
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        if (text) text = ""
        else root.closed()
      } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.shown.length) {
        root.picked(root.shown[0])
      } else return
      event.accepted = true
    }
  }

  Line {
    visible: root.shown.length === 0
    text: root.strings.t(!root.prefs.history && !root.history.items.length ? "history.off"
      : root.history.items.length ? "history.nomatch" : "history.empty")
    opacity: 0.7
  }

  Column {
    width: root.width
    spacing: Style.space(4)
    Repeater {
      model: root.shown
      BorderSurface {
        id: row
        required property var modelData
        readonly property bool hot: hover.containsMouse
        width: root.width
        height: content.implicitHeight + Style.space(16)
        radius: Style.cornerRadius
        color: Style.controlFill(false, hot, root.ink, Commons.Color.accent)
        borderSpec: Border.controlSpec(hot ? "hover-cursor" : "normal", root.ink, Commons.Color.accent)

        MouseArea {
          id: hover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.picked(row.modelData)
        }

        Column {
          id: content
          x: Style.space(10)
          y: Style.space(8)
          width: parent.width - x * 2 - actions.width - Style.space(6)
          spacing: Style.space(3)
          Line {
            text: row.modelData.source
            maximumLineCount: 2
            elide: Text.ElideRight
            opacity: 0.65
          }
          Line {
            text: row.modelData.text
            maximumLineCount: 3
            elide: Text.ElideRight
          }
          Line {
            text: (row.modelData.from || "?").toUpperCase() + " \u{F0054} " + row.modelData.to.toUpperCase()
              + "  ·  " + root.ago(row.modelData.time) + (row.modelData.engine ? "  ·  " + row.modelData.engine : "")
            font.pixelSize: Style.font.caption
            opacity: 0.5
          }
        }

        Row {
          id: actions
          anchors.right: parent.right
          anchors.rightMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          Action {
            text: root.copiedId === row.modelData.id ? "\u{F012C}" : "\u{F018F}"
            tooltipText: root.strings.t(root.copiedId === row.modelData.id ? "copied" : "copy")
            onClicked: {
              Quickshell.clipboardText = row.modelData.text
              root.copiedId = row.modelData.id
              copiedTimer.restart()
            }
          }
          Action {
            text: "\u{F0156}"
            tooltipText: root.strings.t("delete")
            onClicked: root.history.remove(row.modelData.id)
          }
        }
      }
    }
  }

  Item {
    width: root.width
    height: Math.max(keep.implicitHeight, clearAll.implicitHeight)
    Action {
      id: keep
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      bordered: true
      text: (root.prefs.history ? "\u{F03E4}  " : "\u{F040A}  ") + root.strings.t(root.prefs.history ? "history.pause" : "history.resume")
      tooltipText: root.strings.t("history.pause.tip")
      onClicked: root.prefs.setHistory(!root.prefs.history)
    }
    Action {
      id: clearAll
      visible: root.history.items.length > 0
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      bordered: root.confirming
      text: root.strings.t(root.confirming ? "history.clear.sure" : "history.clear")
      onClicked: {
        if (!root.confirming) { root.confirming = true; confirmTimer.restart(); return }
        root.confirming = false
        root.history.clear()
      }
    }
    Timer { id: confirmTimer; interval: 3000; onTriggered: root.confirming = false }
  }
}
