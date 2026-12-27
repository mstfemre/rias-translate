.pragma library

// Shared readers for the JSON files under ~/.local/share/rias-translate and
// ~/.config/rias-translate. Each returns null for a file it can't trust, so a
// caller never overwrites something it failed to read.

function str(value, cap) {
  return typeof value === "string" ? value.slice(0, cap) : ""
}

function json(text) {
  if (typeof text !== "string") return null
  if (!text.trim()) return {}
  try {
    var data = JSON.parse(text)
    return data && typeof data === "object" && !Array.isArray(data) ? data : null
  } catch (error) {
    return null
  }
}

function lang(value) {
  return value === "en" || value === "tr" ? value : ""
}

function history(text) {
  var data = json(text)
  if (!data) return null
  var items = Array.isArray(data.items) ? data.items : []
  return items.slice(0, 500).map(function(item) {
    if (!item || typeof item !== "object") return null
    var source = str(item.source, 5000), result = str(item.text, 20000)
    if (!source || !result) return null
    return {
      id: str(item.id, 40) || String(item.time),
      time: typeof item.time === "number" ? item.time : 0,
      source: source,
      text: result,
      from: lang(item.from),
      to: lang(item.to) || "tr",
      engine: str(item.engine, 20),
      draft: item.draft === true
    }
  }).filter(Boolean)
}

function glossary(text) {
  var data = json(text)
  if (!data) return null
  var entries = Array.isArray(data.entries) ? data.entries : []
  return {
    entries: entries.slice(0, 5000).map(function(entry) {
      if (!entry || typeof entry !== "object") return null
      var en = term(entry.en), tr = term(entry.tr)
      return en && tr ? { en: en, tr: tr } : null
    }).filter(Boolean),
    deeplId: str(data.deeplId, 100),
    syncedHash: str(data.syncedHash, 100)
  }
}

// One line, no tabs: the glossary goes to DeepL as TSV.
function term(value) {
  return str(value, 200).replace(/[\t\r\n]+/g, " ").replace(/\s+/g, " ").trim()
}

function prefs(text) {
  var data = json(text)
  if (!data) return null
  return {
    history: data.history !== false,
    context: str(data.context, 2000)
  }
}

// A glossary term counts only as a whole word, so "art" stays out of "start".
function mentions(text, phrase) {
  if (!phrase) return false
  var hay = text.toLocaleLowerCase(), needle = phrase.toLocaleLowerCase()
  var at = hay.indexOf(needle)
  while (at >= 0) {
    var before = at > 0 ? hay.charAt(at - 1) : " "
    var after = hay.charAt(at + needle.length) || " "
    if (!/[\p{L}\p{N}]/u.test(before) && !/[\p{L}\p{N}]/u.test(after)) return true
    at = hay.indexOf(needle, at + 1)
  }
  return false
}
