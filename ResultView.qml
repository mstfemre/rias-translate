import QtQuick
import qs.Commons
import qs.Commons as Commons

// The translation, then dictionary entries when the text was a word.
Column {
  id: root

  required property var translator
  required property var strings
  // For text read off the screen, which can be misread.
  property bool showSource: false
  readonly property var result: translator.result
  readonly property color ink: Commons.Color.popups.text

  spacing: Style.space(10)

  component Line: Text {
    width: root.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: root.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Line {
    visible: text !== ""
    text: root.translator.failure ? root.strings.t("error." + root.translator.failure)
      : root.translator.busy && !root.result ? root.strings.t("loading") : ""
    opacity: 0.75
    font.pixelSize: Style.font.body
  }

  Line {
    visible: root.showSource && root.translator.sourceText !== ""
    text: root.translator.sourceText
    opacity: 0.65
  }

  TextEdit {
    visible: !!root.result
    width: root.width
    textFormat: TextEdit.PlainText
    text: root.result ? root.result.text : ""
    readOnly: true
    selectByMouse: true
    wrapMode: TextEdit.Wrap
    color: root.ink
    opacity: root.translator.busy ? 0.5 : 1
    selectionColor: Style.selectionFillFor(root.ink, Commons.Color.accent)
    selectedTextColor: root.ink
    font.family: Style.font.family
    font.pixelSize: text.length < 60 ? Style.font.title : Style.font.subtitle
  }

  Line {
    visible: !!root.result && root.result.sound !== ""
    text: root.result && root.result.sound ? "/" + root.result.sound + "/" : ""
    opacity: 0.7
  }

  Column {
    visible: words.count > 0
    width: root.width
    spacing: Style.space(4)
    Repeater {
      id: words
      model: root.result ? root.result.words : []
      Line {
        required property var modelData
        text: modelData.kind ? modelData.kind + ": " + modelData.terms : modelData.terms
      }
    }
  }

  Rectangle {
    visible: meanings.count > 0
    width: root.width
    height: 1
    color: Commons.Color.popups.border
    opacity: 0.45
  }

  Repeater {
    id: meanings
    model: root.result ? root.result.meanings : []
    Column {
      id: meaning
      required property var modelData
      width: root.width
      spacing: Style.space(2)
      Line { text: meaning.modelData.gloss }
      Line {
        visible: text !== ""
        text: meaning.modelData.example ? "“" + meaning.modelData.example + "”" : ""
        font.italic: true
        opacity: 0.7
      }
    }
  }

  Line {
    visible: text !== ""
    text: !root.result ? "" : root.translator.notice ? root.strings.t("notice." + root.translator.notice) : ""
    opacity: 0.7
  }

  Line {
    visible: root.translator.truncated && !!root.result
    text: root.strings.t("truncated").arg(Commons.I18n.formatNumber(root.translator.maxChars))
    opacity: 0.7
  }
}
