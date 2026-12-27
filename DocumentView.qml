import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A whole file through DeepL: pick or drop it, see what it will cost, then
// the translation is saved next to it as name.TR.ext.
Column {
  id: root

  required property var usage
  required property var strings
  readonly property color ink: Commons.Color.popups.text
  readonly property string script: Qt.resolvedUrl("scripts/deepl.py").toString().replace("file://", "")

  property string path: ""
  property var estimate: null
  property string target: "tr"
  // "", "estimating", "upload", "translating", "download", "done", "error"
  property string stage: ""
  property string error: ""
  property string out: ""
  property real billed: 0
  property real remaining: -1
  property bool glossaryDropped: false
  readonly property bool working: stage === "upload" || stage === "translating" || stage === "download"
  readonly property string name: path ? path.slice(path.lastIndexOf("/") + 1) : ""
  readonly property bool overQuota: !!estimate && estimate.remaining !== null && estimate.remaining !== undefined
    && estimate.billed > estimate.remaining
  signal wantOpen()
  signal closed()

  spacing: Style.space(12)
  activeFocusOnTab: true
  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Escape) closed()
    else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && estimate && !working && !overQuota) start()
    else if (event.key === Qt.Key_O && (event.modifiers & Qt.ControlModifier) && !picker.running) picker.running = true
    else return
    event.accepted = true
  }

  function choose(file) {
    if (working || estimator.running) return
    path = file
    estimate = null
    out = ""
    error = ""
    stage = "estimating"
    estimator.command = ["python3", script, "doc-estimate", file]
    estimator.running = true
  }

  function start() {
    if (!estimate || working) return
    stage = "upload"
    error = ""
    out = ""
    remaining = -1
    glossaryDropped = false
    translator.command = ["python3", script, "doc", path, "--to", target, "--from", target === "tr" ? "en" : "tr"]
    translator.running = true
  }

  function cancel() {
    translator.running = false
    stage = "error"
    error = "cancelled"
  }

  function number(n) { return Commons.I18n.formatNumber(Math.round(n)) }
  function size(bytes) {
    if (bytes < 1024) return bytes + " B"
    if (bytes < 1048576) return (bytes / 1024).toFixed(0) + " KB"
    return (bytes / 1048576).toFixed(1) + " MB"
  }
  function fromUrl(url) {
    var s = url.toString()
    return s.indexOf("file://") === 0 ? decodeURIComponent(s.slice(7)) : ""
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

  Process {
    id: picker
    command: ["zenity", "--file-selection", "--title=" + root.strings.t("doc.pick"),
      "--file-filter=" + root.strings.t("doc.filter") + " | *.docx *.doc *.pptx *.xlsx *.pdf *.odt *.rtf *.txt *.htm *.html *.srt *.xlf *.xliff *.jpg *.jpeg *.png"]
    stdout: StdioCollector {
      onStreamFinished: {
        var file = text.trim()
        root.wantOpen()
        if (file) root.choose(file)
      }
    }
  }

  Process {
    id: estimator
    stdout: StdioCollector {
      onStreamFinished: {
        var data = null
        try { data = JSON.parse(text) } catch (e) { }
        if (data && data.ok) { root.estimate = data; root.stage = "" }
        else { root.stage = "error"; root.error = (data && data.error) || "failed" }
      }
    }
  }

  Process {
    id: translator
    stdout: SplitParser {
      onRead: function(line) {
        var data = null
        try { data = JSON.parse(line) } catch (e) { return }
        if (!data || !data.stage) return
        // DeepL refused the glossary and the file goes again without it.
        if (data.stage === "notice") { root.glossaryDropped = true; return }
        if (data.stage === "translating" && typeof data.remaining === "number") root.remaining = data.remaining
        if (data.stage === "done") { root.out = data.out || ""; root.billed = data.billed || 0; root.usage.refresh(true) }
        if (data.stage === "error") root.error = data.error || "failed"
        root.stage = data.stage
      }
    }
    onExited: if (root.working) { root.stage = "error"; root.error = root.error || "failed" }
  }

  // The drop target and the picked file.
  BorderSurface {
    width: root.width
    height: Math.max(Style.space(96), drop.implicitHeight + Style.space(28))
    radius: Style.cornerRadius
    color: Style.controlFill(dropArea.containsDrag, pickArea.containsMouse, root.ink, Commons.Color.accent)
    borderSpec: Border.controlSpec(dropArea.containsDrag ? "focus" : pickArea.containsMouse ? "hover-cursor" : "normal",
      root.ink, Commons.Color.accent)

    DropArea {
      id: dropArea
      anchors.fill: parent
      onDropped: function(event) {
        if (event.hasUrls && event.urls.length) {
          var file = root.fromUrl(event.urls[0])
          if (file) root.choose(file)
        }
      }
    }
    MouseArea {
      id: pickArea
      anchors.fill: parent
      hoverEnabled: true
      enabled: !root.working
      cursorShape: Qt.PointingHandCursor
      onClicked: if (!picker.running) picker.running = true
    }

    Column {
      id: drop
      anchors.centerIn: parent
      width: parent.width - Style.space(28)
      spacing: Style.space(4)
      Line {
        horizontalAlignment: Text.AlignHCenter
        text: root.path ? "\u{F0219}" : "\u{F0552}"
        font.pixelSize: Style.font.title
        opacity: 0.8
      }
      Line {
        horizontalAlignment: Text.AlignHCenter
        text: root.path ? root.name : root.strings.t("doc.drop")
        elide: Text.ElideMiddle
        maximumLineCount: 2
      }
      Line {
        horizontalAlignment: Text.AlignHCenter
        visible: text !== ""
        font.pixelSize: Style.font.caption
        opacity: 0.6
        text: root.stage === "estimating" ? root.strings.t("doc.checking")
          : root.estimate ? root.size(root.estimate.size) + "  ·  " + root.strings.t("doc.change")
          : root.path ? "" : root.strings.t("doc.types")
      }
    }
  }

  // Cost, before anything leaves the computer.
  Column {
    visible: !!root.estimate && root.stage !== "done"
    width: root.width
    spacing: Style.space(4)
    Line {
      text: !root.estimate ? "" : root.strings.t(root.estimate.minimum ? "doc.cost.min" : "doc.cost")
        .arg(root.number(root.estimate.billed))
    }
    Line {
      visible: !!root.estimate && root.estimate.remaining !== null && root.estimate.remaining !== undefined
      text: !visible ? "" : root.strings.t("doc.left").arg(root.number(root.estimate.remaining))
      opacity: 0.65
    }
    Line {
      visible: root.overQuota
      text: root.strings.t("doc.over")
      color: Commons.Color.warning
    }
  }

  Item {
    visible: !!root.estimate && root.stage !== "done"
    width: root.width
    height: Math.max(direction.implicitHeight, go.implicitHeight)
    Action {
      id: direction
      anchors.left: parent.left
      bordered: true
      enabled: !root.working
      text: (root.target === "tr" ? "EN" : "TR") + "  \u{F0054}  " + root.target.toUpperCase()
      tooltipText: root.strings.t("doc.direction")
      onClicked: root.target = root.target === "tr" ? "en" : "tr"
    }
    Action {
      id: go
      anchors.right: parent.right
      bordered: true
      selected: !root.working
      enabled: !root.overQuota || root.working
      opacity: enabled ? 1 : 0.5
      text: root.working ? root.strings.t("doc.cancel") : root.strings.t("doc.translate")
      onClicked: root.working ? root.cancel() : root.start()
    }
  }

  Line {
    visible: root.working || root.stage === "error"
    font.pixelSize: Style.font.body
    opacity: 0.8
    text: root.stage === "upload" ? root.strings.t("doc.uploading")
      : root.stage === "translating" ? (root.remaining > 0 ? root.strings.t("doc.translating.eta").arg(Math.ceil(root.remaining))
        : root.strings.t("doc.translating"))
      : root.stage === "download" ? root.strings.t("doc.downloading")
      : root.stage === "error" ? root.strings.t("doc.error." + (["key", "quota", "network", "busy", "unsupported", "toolarge",
        "notfound", "cancelled"].indexOf(root.error) >= 0 ? root.error : "failed"))
      : ""
  }

  Column {
    visible: root.stage === "done"
    width: root.width
    spacing: Style.space(8)
    Line {
      text: "\u{F012C}  " + root.strings.t("doc.done").arg(root.out.slice(root.out.lastIndexOf("/") + 1))
      font.pixelSize: Style.font.body
    }
    Line {
      visible: root.glossaryDropped
      text: root.strings.t("doc.noglossary")
      opacity: 0.6
      font.pixelSize: Style.font.caption
    }
    Line {
      visible: root.billed > 0
      text: root.strings.t("doc.billed").arg(root.number(root.billed))
      opacity: 0.6
      font.pixelSize: Style.font.caption
    }
    Row {
      spacing: Style.space(6)
      Action {
        bordered: true
        selected: true
        text: root.strings.t("doc.open")
        onClicked: { Quickshell.execDetached(["xdg-open", root.out]); root.closed() }
      }
      Action {
        bordered: true
        text: root.strings.t("doc.folder")
        onClicked: { Quickshell.execDetached(["xdg-open", root.out.slice(0, root.out.lastIndexOf("/")) || "/"]); root.closed() }
      }
      Action {
        text: root.strings.t("doc.another")
        onClicked: { root.path = ""; root.estimate = null; root.stage = ""; root.out = "" }
      }
    }
  }
}
