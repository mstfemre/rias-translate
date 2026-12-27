.pragma library

function str(value, cap) {
  return typeof value === "string" ? value.slice(0, cap) : ""
}

function list(value, cap) {
  return Array.isArray(value) ? value.slice(0, cap) : []
}

// encodeURIComponent throws on half a surrogate pair, which a cut-off or odd
// selection can hold.
function encode(text) {
  return encodeURIComponent(text.replace(/[\uD800-\uDBFF](?![\uDC00-\uDFFF])/g, "")
    .replace(/(^|[^\uD800-\uDBFF])[\uDC00-\uDFFF]/g, "$1"))
}

// Google's JSON to { source, target, text, sound, words, meanings }, or null.
function response(body, target) {
  if (typeof body !== "string" || body.length > 1000000) return null
  var data
  try { data = JSON.parse(body) } catch (error) { return null }
  if (!data || typeof data !== "object") return null

  var text = "", sound = ""
  list(data.sentences, 2000).forEach(function(part) {
    if (!part) return
    text += str(part.trans, 20000)
    sound = sound || str(part.src_translit, 80)
  })
  text = text.trim().slice(0, 20000)
  if (!text) return null

  var words = list(data.dict, 4).map(function(group) {
    return {
      kind: str(group && group.pos, 40),
      terms: list(group && group.terms, 6).map(function(term) { return str(term, 80) }).filter(Boolean).join(", ")
    }
  }).filter(function(group) { return group.terms })

  var meanings = []
  list(data.definitions, 3).forEach(function(group) {
    list(group && group.entry, 2).forEach(function(entry) {
      var gloss = str(entry && entry.gloss, 400)
      if (gloss && meanings.length < 4)
        meanings.push({ kind: str(group.pos, 40), gloss: gloss, example: str(entry.example, 300) })
    })
  })

  return {
    engine: "Google", source: str(data.src, 12), target: target, text: text,
    // Only a short lookup is worth a pronunciation line.
    sound: words.length || meanings.length ? sound : "",
    words: words, meanings: meanings
  }
}

// DeepL's JSON to the same shape, or null.
function deepl(body, target) {
  if (typeof body !== "string" || body.length > 1000000) return null
  var data
  try { data = JSON.parse(body) } catch (error) { return null }
  var first = list(data && data.translations, 1)[0]
  var text = str(first && first.text, 20000).trim()
  if (!text) return null
  return {
    engine: "DeepL", source: str(first.detected_source_language, 12).toLowerCase().split("-")[0],
    target: target, text: text, sound: "", words: [], meanings: []
  }
}

// A cheap guess that saves DeepL quota; a wrong one costs a second request.
function looksTurkish(text) {
  return /[ığşİĞŞ]/.test(text)
    // ç, ö and ü are German and French too; with none of those languages' own
    // letters they are Turkish (and other text goes to English either way).
    || (/[çöüÇÖÜ]/.test(text) && !/[äßéèêàâœëïÄÉÈÊÀ]/.test(text))
    || (text.toLowerCase().match(/(^|\s)(ve|bir|bu|da|de|ne|mi|ben|sen|için|çok|ama|var|yok|gibi|nasıl|daha)(?=\s|[.,!?]|$)/g) || []).length > 1
}
