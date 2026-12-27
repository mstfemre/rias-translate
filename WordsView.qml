import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Today's review, then every saved word. Space shows the answer, 1 = again, 2 = got it.
Column {
  id: root

  required property var book
  required property var speaker
  required property var strings
  readonly property color ink: Commons.Color.popups.text
  readonly property var card: book.due.length ? book.due[0] : null
  property bool revealed: false
  signal closed()

  spacing: Style.space(12)
  activeFocusOnTab: true
  onCardChanged: if (!card || card.word !== shownWord) { shownWord = card ? card.word : ""; revealed = false }
  property string shownWord: ""

  function answer(knew) {
    if (!card || !revealed) return
    revealed = false
    book.answer(card.word, knew)
  }

  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Escape) closed()
    else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { if (card) revealed = true }
    else if (event.key === Qt.Key_1) answer(false)
    else if (event.key === Qt.Key_2) answer(true)
    else return
    event.accepted = true
  }

  component Line: Text {
    width: parent ? parent.width : 0
    visible: text !== ""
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

  Line {
    visible: !root.card
    text: root.strings.t(root.book.words.length ? "words.done" : "words.empty")
    opacity: 0.75
  }

  BorderSurface {
    visible: !!root.card
    width: root.width
    height: review.implicitHeight + Style.space(28)
    color: Style.controlFill(false, false, root.ink, Commons.Color.accent)
    borderSpec: Border.controlSpec("normal", root.ink, Commons.Color.accent)
    radius: Style.cornerRadius

    Column {
      id: review
      x: Style.space(14)
      y: Style.space(14)
      width: parent.width - x * 2
      spacing: Style.space(8)

      Item {
        width: parent.width
        height: Math.max(front.implicitHeight, listen.implicitHeight)
        Line {
          id: front
          width: parent.width - listen.width - Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: root.card ? root.card.word : ""
          font.pixelSize: Style.font.title
        }
        Action {
          id: listen
          anchors.right: parent.right
          text: root.speaker.speaking ? "\u{F04DB}" : "\u{F057E}"
          tooltipText: root.strings.t(root.speaker.speaking ? "stop" : "listen")
          onClicked: root.speaker.toggle(root.card ? root.card.word : "")
        }
      }
      Column {
        visible: root.revealed && !!root.card
        width: parent.width
        spacing: Style.space(6)
        Line { text: root.card ? root.card.meaning : ""; font.pixelSize: Style.font.subtitle }
        Line { text: root.card && root.card.sound ? "/" + root.card.sound + "/" : ""; opacity: 0.7 }
        Line { text: root.card ? root.card.others : "" }
        Line { text: root.card ? root.card.gloss : ""; opacity: 0.85 }
        Line { text: root.card && root.card.example ? "“" + root.card.example + "”" : ""; font.italic: true; opacity: 0.7 }
      }
      Row {
        spacing: Style.space(6)
        Action { visible: !root.revealed; bordered: true; text: root.strings.t("show"); onClicked: root.revealed = true }
        Action { visible: root.revealed; bordered: true; text: root.strings.t("again"); onClicked: root.answer(false) }
        Action { visible: root.revealed; bordered: true; text: root.strings.t("knew"); onClicked: root.answer(true) }
      }
    }
  }

  Column {
    width: root.width
    spacing: Style.space(2)
    Repeater {
      // Newest first; the words waiting for review stay hidden so the list doesn't give them away.
      model: root.book.words.filter(function(w) { return w.due > root.book.now }).reverse().slice(0, 200)
      Item {
        id: row
        required property var modelData
        width: root.width
        height: Math.max(label.implicitHeight, drop.implicitHeight)
        Line {
          id: label
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - drop.width - Style.space(8)
          text: row.modelData.word + "  ·  " + row.modelData.meaning
          maximumLineCount: 1
          elide: Text.ElideRight
        }
        Action {
          id: drop
          anchors.right: parent.right
          text: "\u{F0156}"
          tooltipText: root.strings.t("delete")
          onClicked: root.book.remove(row.modelData.word)
        }
      }
    }
  }
}
