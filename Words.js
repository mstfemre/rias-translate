.pragma library

var MINUTE = 60000, DAY = 86400000
// Days until a word returns after each right answer in a row.
var STEPS = [1, 3, 7, 16, 35, 90]

function str(value, cap) { return typeof value === "string" ? value.slice(0, cap) : "" }

// The saved list, [] for a missing or empty file, null for a damaged one.
function parse(body) {
  if (!body || !body.trim()) return []
  var data
  try { data = JSON.parse(body) } catch (error) { return null }
  if (!data || !Array.isArray(data.words)) return null
  return data.words.filter(function(w) { return w && typeof w.word === "string" && w.word }).map(function(w) {
    return { word: str(w.word, 80), meaning: str(w.meaning, 200), sound: str(w.sound, 80), others: str(w.others, 300),
      gloss: str(w.gloss, 400), example: str(w.example, 300),
      added: Number(w.added) || 0, due: Number(w.due) || 0, step: Math.max(0, Number(w.step) || 0) }
  })
}

// What a translation would save: always the English side as the word. null when it is too long to learn as one.
function entry(source, result) {
  if (!result) return null
  var english = result.source === "en"
  if (!english && result.target !== "en") return null
  var word = (english ? source : result.text).trim(), meaning = (english ? result.text : source).trim()
  if (!word || !meaning || word.length > 80 || meaning.length > 200 || /\n/.test(word) || word.split(/\s+/).length > 6) return null
  var first = english && result.meanings.length ? result.meanings[0] : null
  return { word: word, meaning: meaning, sound: english ? result.sound : "",
    others: english ? result.words.map(function(g) { return g.kind ? g.kind + ": " + g.terms : g.terms }).slice(0, 2).join("\n") : "",
    gloss: first ? first.gloss : "", example: first ? first.example : "" }
}

function fresh(entry, now) { return Object.assign({}, entry, { added: now, due: now + 10 * MINUTE, step: 0 }) }

function without(list, word) {
  return list.filter(function(w) { return w.word.toLowerCase() !== word.toLowerCase() })
}

function answered(w, knew, now) {
  return Object.assign({}, w, knew
    ? { due: now + STEPS[Math.min(w.step, STEPS.length - 1)] * DAY - 2 * 60 * MINUTE, step: w.step + 1 }
    : { due: now + 10 * MINUTE, step: 0 })
}
