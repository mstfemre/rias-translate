import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "rias.translate"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  readonly property bool opened: popupOpen

  // "translate", "words", "history", "glossary" or "document".
  property string tab: "translate"
  readonly property bool onWords: tab === "words"
  // A history item is being put back: its text must not start a new request.
  property bool restoring: false

  function open() { popupOpen = true }
  function close() { popupOpen = false }
  function toggle() { popupOpen = !popupOpen }

  function showTab(id) {
    tab = id
    if (id === "words") { wordBook.refresh(); wordsView.forceActiveFocus() }
    else if (id === "history") historyView.focusSearch()
    else if (id === "glossary") glossaryView.focusFirst()
    else if (id === "document") documentView.forceActiveFocus()
    else input.forceActiveFocus()
    if (id === "document") usage.refresh(false)
  }

  function restore(item) {
    typing.stop()
    restoring = true
    input.text = item.source
    restoring = false
    engine.restore(item)
    tab = "translate"
    input.forceActiveFocus()
  }

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }
  Prefs { id: prefs }
  History { id: history; paused: !prefs.history }
  Glossary { id: glossary }
  Usage { id: usage }

  Translator {
    id: engine
    history: history
    glossary: glossary
    prefs: prefs
    usage: usage
    drafts: true
    onSwapped: function(text) {
      input.text = text
      typing.stop()
    }
  }

  WordBook { id: wordBook }
  Speaker { id: voice }

  // Wait for a real pause in typing: every request spends DeepL characters.
  Timer {
    id: typing
    interval: 900
    onTriggered: engine.translate(input.text)
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F05CA}"
    tooltipText: wordBook.due.length ? catalog.tn("words.due", wordBook.due.length).arg(Commons.I18n.formatNumber(wordBook.due.length)) : catalog.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggle()
      else root.close()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: root.tab === "words" ? wordsView : root.tab === "history" ? historyView
      : root.tab === "glossary" ? glossaryView : root.tab === "document" ? documentView : input
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(body.implicitHeight, Style.space(620))

    onOpenChanged: {
      wordBook.refresh()
      if (open) usage.refresh(false)
      if (open && root.tab === "translate") input.selectAll()
      else voice.stop()
    }

    Flickable {
      id: scroller
      anchors.fill: parent
      contentHeight: body.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: false
      WheelScroll { flickable: scroller }

      Column {
        id: body
        width: scroller.width
        spacing: Style.space(12)

        Row {
          spacing: Style.space(4)
          Repeater {
            model: [
              { id: "translate", icon: "\u{F05CA}" },
              { id: "words", icon: "\u{F00BA}" },
              { id: "history", icon: "\u{F02DA}" },
              { id: "glossary", icon: "\u{F061D}" },
              { id: "document", icon: "\u{F0219}" }
            ]
            Button {
              required property var modelData
              foreground: Commons.Color.popups.text
              fontSize: Style.font.bodySmall
              selected: root.tab === modelData.id
              text: modelData.icon + "  " + catalog.t("tab." + modelData.id)
                + (modelData.id === "words" && wordBook.due.length ? "  " + Commons.I18n.formatNumber(wordBook.due.length) : "")
              onClicked: root.showTab(modelData.id)
            }
          }
        }

        WordsView {
          id: wordsView
          visible: root.tab === "words"
          width: parent.width
          book: wordBook
          speaker: voice
          strings: catalog
          onClosed: root.close()
        }

        HistoryView {
          id: historyView
          visible: root.tab === "history"
          width: parent.width
          history: history
          prefs: prefs
          strings: catalog
          onPicked: function(item) { root.restore(item) }
          onClosed: root.close()
        }

        GlossaryView {
          id: glossaryView
          visible: root.tab === "glossary"
          width: parent.width
          glossary: glossary
          prefs: prefs
          strings: catalog
          onClosed: root.close()
        }

        DocumentView {
          id: documentView
          visible: root.tab === "document"
          width: parent.width
          usage: usage
          strings: catalog
          onWantOpen: root.open()
          onClosed: root.close()
        }

        BorderSurface {
          visible: root.tab === "translate"
          width: parent.width
          height: Math.max(Style.space(84), Math.min(Style.space(200), input.implicitHeight))
          color: Style.controlFill(input.activeFocus, false, Commons.Color.popups.text, Commons.Color.accent)
          borderSpec: Border.controlSpec(input.activeFocus ? "focus" : "normal", Commons.Color.popups.text, Commons.Color.accent)
          radius: Style.cornerRadius

          ScrollView {
            anchors.fill: parent
            TextArea {
              id: input
              textFormat: TextEdit.PlainText
              wrapMode: TextEdit.Wrap
              selectByMouse: true
              padding: Style.space(10)
              background: null
              color: Commons.Color.popups.text
              placeholderText: catalog.t("placeholder")
              placeholderTextColor: Qt.alpha(Commons.Color.popups.text, 0.55)
              selectionColor: Style.selectionFillFor(Commons.Color.popups.text, Commons.Color.accent)
              selectedTextColor: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              onTextChanged: {
                if (root.restoring) return
                if (text.trim()) typing.restart()
                else { typing.stop(); engine.reset(true) }
              }
              Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) root.close()
                else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                  typing.stop()
                  engine.translate(text)
                } else return
                event.accepted = true
              }
            }
          }
        }

        Toolbar {
          visible: root.tab === "translate"
          book: wordBook
          speaker: voice
          width: parent.width
          translator: engine
          strings: catalog
          clearable: true
          onCleared: { input.clear(); input.forceActiveFocus() }
        }

        ResultView {
          visible: root.tab === "translate" && (engine.busy || !!engine.result || engine.failure !== "")
          width: parent.width
          translator: engine
          strings: catalog
        }

        // DeepL characters used of the plan, colored from 90%.
        Column {
          visible: usage.known && (root.tab === "translate" || root.tab === "document")
          width: parent.width
          spacing: Style.space(4)
          Rectangle {
            width: parent.width
            height: Math.max(2, Style.space(3))
            radius: height / 2
            color: Qt.alpha(Commons.Color.popups.text, 0.12)
            Rectangle {
              width: Math.max(height, parent.width * usage.ratio)
              height: parent.height
              radius: parent.radius
              color: usage.ratio >= 0.9 ? Commons.Color.warning : Commons.Color.accent
            }
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            color: usage.ratio >= 0.9 ? Commons.Color.warning : Commons.Color.popups.text
            opacity: usage.ratio >= 0.9 ? 1 : 0.55
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            text: catalog.t("usage").arg(Math.round(usage.ratio * 100))
              .arg(Commons.I18n.formatNumber(usage.count)).arg(Commons.I18n.formatNumber(usage.limit))
          }
        }
      }
    }
  }
}
