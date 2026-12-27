import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Terms DeepL must always translate one way, in both directions, and the
// context sent with every translation.
Column {
  id: root

  required property var glossary
  required property var prefs
  required property var strings
  readonly property color ink: Commons.Color.popups.text
  property string filterText: ""
  readonly property var shown: glossary.entries.filter(function(e) {
    var q = root.filterText.trim().toLocaleLowerCase()
    return !q || e.en.toLocaleLowerCase().indexOf(q) >= 0 || e.tr.toLocaleLowerCase().indexOf(q) >= 0
  }).slice().reverse()
  signal closed()

  spacing: Style.space(10)

  function focusFirst() { english.forceActiveFocus() }

  function add() {
    if (!glossary.add(english.text, turkish.text)) return
    english.text = ""
    turkish.text = ""
    english.forceActiveFocus()
  }

  function keys(event, field) {
    if (event.key === Qt.Key_Escape) root.closed()
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      if (field === english && !turkish.text) turkish.forceActiveFocus()
      else root.add()
    } else return
    event.accepted = true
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
  component Field: TextField {
    foreground: root.ink
    font.pixelSize: Style.font.bodySmall
  }

  Line {
    text: root.strings.t("glossary.hint")
    opacity: 0.65
  }

  Row {
    width: root.width
    spacing: Style.space(6)
    Field {
      id: english
      width: (root.width - addButton.width - Style.space(12)) / 2
      placeholderText: root.strings.t("glossary.en")
      Keys.onPressed: function(event) { root.keys(event, english) }
    }
    Field {
      id: turkish
      width: english.width
      placeholderText: root.strings.t("glossary.tr")
      Keys.onPressed: function(event) { root.keys(event, turkish) }
    }
    Action {
      id: addButton
      bordered: true
      enabled: english.text.trim() !== "" && turkish.text.trim() !== ""
      opacity: enabled ? 1 : 0.5
      text: root.strings.t("glossary.add")
      onClicked: root.add()
    }
  }

  Item {
    width: root.width
    height: Math.max(state.implicitHeight, syncButton.implicitHeight)
    Line {
      id: state
      width: parent.width - syncButton.width - Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      font.pixelSize: Style.font.caption
      opacity: 0.6
      text: {
        var n = root.glossary.entries.length
        var count = root.strings.tn("glossary.count", n).arg(Commons.I18n.formatNumber(n))
        var s = root.glossary.status
        if (s === "syncing") return count + "  ·  " + root.strings.t("glossary.syncing")
        if (s === "synced" || (!s && root.glossary.deeplId)) return count + "  ·  " + root.strings.t("glossary.synced")
        if (s === "key") return count + "  ·  " + root.strings.t("glossary.nokey")
        if (s) return count + "  ·  " + root.strings.t("glossary.failed")
        return n ? count + "  ·  " + root.strings.t("glossary.local") : count
      }
    }
    Action {
      id: syncButton
      visible: root.glossary.entries.length > 0 && root.glossary.status !== "syncing"
        && (root.glossary.status !== "" && root.glossary.status !== "synced" || !root.glossary.deeplId)
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: "\u{F0450}  " + root.strings.t("glossary.sync")
      onClicked: root.glossary.sync()
    }
  }

  Field {
    visible: root.glossary.entries.length > 8
    width: root.width
    placeholderText: root.strings.t("glossary.search")
    onTextChanged: root.filterText = text
  }

  Column {
    width: root.width
    spacing: Style.space(2)
    Repeater {
      model: root.shown.slice(0, 300)
      Item {
        id: row
        required property var modelData
        width: root.width
        height: Math.max(label.implicitHeight, drop.implicitHeight)
        Line {
          id: label
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - drop.width - Style.space(8)
          text: row.modelData.en + "  \u{F0054}  " + row.modelData.tr
          maximumLineCount: 1
          elide: Text.ElideRight
        }
        Action {
          id: drop
          anchors.right: parent.right
          text: "\u{F0156}"
          tooltipText: root.strings.t("delete")
          onClicked: root.glossary.remove(row.modelData.en)
        }
      }
    }
  }

  Rectangle { width: root.width; height: 1; color: root.ink; opacity: 0.12 }

  Line {
    text: root.strings.t("context.title")
    font.pixelSize: Style.font.body
  }
  Line {
    text: root.strings.t("context.hint")
    opacity: 0.65
  }
  Field {
    id: context
    width: root.width
    placeholderText: root.strings.t("context.placeholder")
    text: root.prefs.context
    onEditingFinished: if (text.trim() !== root.prefs.context) root.prefs.setContext(text)
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) { text = root.prefs.context; root.closed(); event.accepted = true }
    }
  }
}
