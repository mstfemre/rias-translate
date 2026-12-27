import QtQuick
import Quickshell
import Quickshell.Io
import "Parse.js" as Parse

// One translation at a time. With a key in ~/.config/rias-translate/deepl.key
// DeepL does every translation; for a word or two Google only adds dictionary
// entries below it. Without a key, or when DeepL can't answer, Google
// translates. Requests run in the shell's own network stack, so the
// connection stays warm.
Item {
  id: root

  readonly property int maxChars: 5000

  property string sourceText: ""
  // "" is English to Turkish, turning around by itself for Turkish text.
  property string wantedTarget: ""
  property var result: null
  property bool busy: false
  property string failure: ""
  property bool truncated: false
  // Why DeepL was passed over for the shown result: "", "key", "quota" or "down".
  property string notice: ""

  property string keyPath: Quickshell.env("HOME") + "/.config/rias-translate/deepl.key"
  property string deeplHost: ""
  property bool dictionary: true
  // Optional stores: History records every result, Glossary and Prefs shape
  // DeepL requests, Usage refreshes after DeepL counts characters.
  property var history: null
  property var glossary: null
  property var prefs: null
  property var usage: null
  // DeepL refused the glossary (deleted, or a pair it doesn't take): retry without.
  property bool glossaryFailed: false
  // DeepL said this text is English, so its English glossary terms apply.
  property bool englishConfirmed: false
  // Set by the bar: its text arrives as typing drafts (see History.record).
  property bool drafts: false

  readonly property string shownSource: result ? result.source : ""
  readonly property string shownTarget: result ? result.target : (wantedTarget || "tr")

  property int serial: 0
  property var request: null
  property var cache: ({})
  property var cacheKeys: []

  function reset(keepDirection) {
    cancel()
    sourceText = ""
    if (!keepDirection) wantedTarget = ""
    result = null
    failure = ""
    notice = ""
    truncated = false
  }

  function cancel() {
    serial++
    deadline.stop()
    retry.stop()
    busy = false
    if (request) {
      var old = request
      request = null
      old.abort()
    }
  }

  function translate(text) {
    cancel()
    var clean = String(text || "").replace(/\u0000/g, "").trim()
    truncated = clean.length > maxChars
    sourceText = clean.slice(0, maxChars)
    failure = ""
    notice = ""
    glossaryFailed = false
    englishConfirmed = false
    if (!sourceText) {
      result = null
      return
    }
    busy = true
    keyFile.reload()
    var key = keyFile.text().trim()
    if (/^[\x21-\x7e]{10,200}$/.test(key)) {
      var target = wantedTarget || (Parse.looksTurkish(sourceText) ? "en" : "tr")
      // A few letters are too little to detect: DeepL takes "hi" for Tsonga.
      sendDeepl(target, key, false, 0, brief ? (target === "tr" ? "en" : "tr") : "")
    }
    else send(wantedTarget || "tr")
  }

  readonly property bool brief: sourceText.split(/\s+/).length <= 3

  signal swapped(string text)
  // One translate() ended, with result or failure set.
  signal settled()

  function flip() {
    var other = shownTarget === "tr" ? "en" : "tr"
    // Both sides are already here, so trading places needs no request.
    if (result && !busy && result.source === other) {
      var original = sourceText
      sourceText = result.text
      wantedTarget = other === "en" ? "en" : ""
      notice = ""
      result = { engine: result.engine, source: result.target, target: other, text: original,
        sound: "", words: [], meanings: [] }
      swapped(sourceText)
      return
    }
    wantedTarget = other === "en" ? "en" : ""
    if (sourceText) translate(sourceText)
  }

  // Shows a past translation from history without asking anyone again.
  function restore(item) {
    cancel()
    sourceText = item.source
    wantedTarget = item.to === "en" ? "en" : ""
    failure = ""
    notice = ""
    truncated = false
    result = { engine: item.engine, source: item.from || (item.to === "en" ? "tr" : "en"), target: item.to,
      text: item.text, sound: "", words: [], meanings: [] }
  }

  function finish(value, reason) {
    deadline.stop()
    request = null
    busy = false
    result = value
    failure = reason || ""
    if (value && history) history.record(sourceText, value, drafts)
    settled()
  }

  function fail(reason) { finish(null, reason) }

  function remember(key, value) {
    cache[key] = value
    cacheKeys.push(key)
    if (cacheKeys.length > 60) delete cache[cacheKeys.shift()]
  }

  function received(value) {
    if (!wantedTarget && value.source === "tr" && value.target === "tr") send("en")
    else finish(value)
  }

  function fallBack(reason) {
    notice = reason
    send(wantedTarget || "tr")
  }

  // spoken: the language to assume, "" lets DeepL detect it.
  function sendDeepl(target, key, retried, tries, spoken) {
    spoken = spoken || ""
    // A glossary fixes the source language, so it goes only with text whose
    // language is known: Turkish letters, or DeepL already called it English.
    var glossaryHit = glossary && !glossaryFailed ? glossary.idFor(sourceText, target) : ""
    var glossaryId = glossaryHit && (target === "en" ? Parse.looksTurkish(sourceText) : englishConfirmed) ? glossaryHit : ""
    var context = prefs ? prefs.context : ""
    var cacheKey = "deepl " + spoken + target + " " + glossaryId + " " + context + "\n" + sourceText
    if (cache[cacheKey]) {
      finish(cache[cacheKey])
      return
    }
    var mine = serial
    var xhr = new XMLHttpRequest()
    request = xhr
    deadline.deepl = true
    deadline.restart()
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE || mine !== root.serial) return
      if (glossaryId && (xhr.status === 400 || xhr.status === 404)) {
        root.glossaryFailed = true
        // Gone from DeepL (deleted there, or another key): upload it again.
        if (root.glossary) root.glossary.heal()
        return root.sendDeepl(target, key, retried, tries, spoken)
      }
      if (xhr.status === 403) return root.fallBack("key")
      if (xhr.status === 456) return root.fallBack("quota")
      if (xhr.status === 429 && tries < 2) {
        deadline.stop()
        retry.again = function() { root.sendDeepl(target, key, retried, tries + 1, spoken) }
        retry.interval = 700 * (tries + 1)
        return retry.restart()
      }
      if (xhr.status === 429) return root.fallBack("busy")
      var value = xhr.status === 200 ? Parse.deepl(xhr.responseText, target) : null
      if (!value) return root.fallBack("down")
      var other = target === "tr" ? "en" : "tr"
      if (root.brief && spoken && !root.wantedTarget
          && value.text.toLocaleLowerCase() === root.sourceText.toLocaleLowerCase()) {
        if (!retried) return root.sendDeepl(other, key, true, 0, target)
        // The same in both languages, like "lol": stay with English to Turkish.
        value.source = "en"
        value.target = "tr"
      }
      // The guess was wrong and the text already was in the target language.
      if (!root.wantedTarget && !retried && value.source === target)
        return root.sendDeepl(target === "tr" ? "en" : "tr", key, true, 0)
      // English after all, and a glossary term is in it: ask again with the glossary.
      if (!glossaryId && glossaryHit && target === "tr" && value.source === "en" && !root.englishConfirmed) {
        root.englishConfirmed = true
        return root.sendDeepl(target, key, retried, 0, spoken)
      }
      if (glossaryId) value.glossary = true
      root.remember(cacheKey, value)
      root.finish(value)
      if (root.usage) root.usage.bump()
      if (root.dictionary && root.sourceText.split(/\s+/).length <= 2) root.lookUp(value, cacheKey)
    }
    var host = deeplHost || (key.endsWith(":fx") ? "https://api-free.deepl.com" : "https://api.deepl.com")
    xhr.open("POST", host + "/v2/translate")
    xhr.setRequestHeader("Content-Type", "application/json")
    xhr.setRequestHeader("Authorization", "DeepL-Auth-Key " + key)
    var body = { text: [sourceText], target_lang: target === "en" ? "EN-US" : "TR",
      model_type: "prefer_quality_optimized" }
    if (spoken) body.source_lang = spoken.toUpperCase()
    // A glossary needs the source language; a term from that side is in the text.
    if (glossaryId) {
      body.glossary_id = glossaryId
      body.source_lang = target === "tr" ? "EN" : "TR"
    }
    if (context) body.context = context
    xhr.send(JSON.stringify(body))
  }

  // Dictionary entries for a DeepL result; it is already on screen, so a
  // failure here just leaves them out.
  function lookUp(value, cacheKey) {
    var xhr = google(value.source, value.target, function() {
      var extra = xhr.status === 200 ? Parse.response(xhr.responseText, value.target) : null
      if (!extra || extra.source !== value.source) return
      var full = Object.assign({}, value, { sound: extra.sound, words: extra.words, meanings: extra.meanings })
      root.cache[cacheKey] = full
      if (root.result === value) root.result = full
    })
  }

  function google(spoken, target, done) {
    var xhr = new XMLHttpRequest()
    xhr.onreadystatechange = function() { if (xhr.readyState === XMLHttpRequest.DONE) done() }
    xhr.open("POST", "https://translate.googleapis.com/translate_a/single?client=gtx&sl=" + spoken + "&tl="
      + target + "&hl=" + target + "&dt=t&dt=bd&dt=md&dt=ex&dt=rm&dj=1&ie=UTF-8&oe=UTF-8")
    xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded;charset=UTF-8")
    xhr.send("q=" + Parse.encode(sourceText))
    return xhr
  }

  function send(target) {
    var key = target + "\n" + sourceText
    if (cache[key]) {
      received(cache[key])
      return
    }
    var mine = serial
    deadline.deepl = false
    deadline.restart()
    var xhr = google("auto", target, function() {
      if (mine !== root.serial) return
      if (xhr.status === 429) return root.fail("busy")
      var value = xhr.status === 200 ? Parse.response(xhr.responseText, target) : null
      if (!value) return root.fail("network")
      root.remember(key, value)
      root.received(value)
    })
    request = xhr
  }

  Timer {
    id: retry
    property var again: null
    onTriggered: again()
  }

  Timer {
    id: deadline
    property bool deepl: false
    interval: deepl ? 6000 : 8000
    onTriggered: {
      root.cancel()
      if (deepl) {
        root.busy = true
        root.fallBack("down")
      } else {
        root.fail("network")
      }
    }
  }

  // Read on each translation, so a new key works at once.
  FileView {
    id: keyFile
    path: root.keyPath
    blockAllReads: true
    printErrors: false
  }
}
