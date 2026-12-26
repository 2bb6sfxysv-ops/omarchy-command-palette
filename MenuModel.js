function stripJsonc(raw) {
  return String(raw || "")
    .replace(/^\s*\/\/[^\n]*(\n|$)/gm, "")
    .replace(/,(\s*[}\]])/g, "$1")
}

function normalizeAliases(value) {
  if (Array.isArray(value)) return value.filter(function(v) { return v })
  if (typeof value === "string" && value) return [value]
  return []
}

function normalizeItem(id, raw) {
  var value = raw || {}
  var aliases = normalizeAliases(value.aliases)
  var parent = value.parent
  if (parent === undefined)
    parent = id.indexOf(".") >= 0 ? id.split(".").slice(0, -1).join(".") : "root"
  if (id === "root") parent = ""

  var kind = value.action ? "action" : (value.target ? "link" : "menu")

  return {
    id: id,
    parent: parent,
    kind: kind,
    icon: value.icon || "",
    iconFont: value.iconFont || "",
    label: value.label || id,
    title: value.title || "",
    target: value.target || "",
    description: value.description || "",
    action: value.action || "",
    provider: value.provider || "",
    aliases: aliases,
    // Search-only terms: matched by nameSearchText, never by resolveRoute.
    // Translations put the English label here so English search keeps
    // working without making English words routable commands.
    searchTerms: normalizeAliases(value.searchTerms),
    when: value.when || "",
    checked: value.checked || "",
    disabled: value.disabled || "",
    alt: value.alt || "",
    important: value.important === true
  }
}

function parseMenuJsonc(raw) {
  return readMenuJsonc(raw) || []
}

// Like parseMenuJsonc, but null when the text is not a menu at all: what a
// reader sees of a file caught mid-write by an update, a checkout or an
// editor's save. A file of nothing but comments is still an empty menu.
function readMenuJsonc(raw) {
  var stripped = stripJsonc(raw)
  if (!stripped.trim()) return []

  var parsed
  try {
    parsed = JSON.parse(stripped)
  } catch (e) {
    return null
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) return null

  var source = (parsed.items && typeof parsed.items === "object" && !Array.isArray(parsed.items))
    ? parsed.items
    : parsed
  var out = []
  for (var id in source) {
    var entry = source[id]
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue
    out.push(normalizeItem(id, entry))
  }
  return out
}

// The rows a watched menu file leaves after a read. An update, a checkout or
// an editor's save can be read mid-write, and that read must not replace good
// rows with nothing, so it keeps the previous ones until a later read finds
// the file whole. The shipped menu is never legitimately empty, so for it
// (required) an empty read is mid-write too.
function keepMenuRows(previous, raw, required) {
  var items = readMenuJsonc(raw)
  if (!items || (required && items.length === 0)) return previous
  return items
}

// The root row has no JSONC entry, so the merge injects it when neither
// source supplies one; only then does rootLabel (the catalog's translation
// of "Go") apply. A root row from either source keeps its own label, so a
// user-supplied heading is never overwritten by the catalog.
function mergeMenuSources(defaultItems, userItems, rootLabel) {
  var nextItems = ({})
  var nextOrder = []
  var sources = [defaultItems || [], userItems || []]

  for (var s = 0; s < sources.length; s++) {
    var src = sources[s]
    for (var i = 0; i < src.length; i++) {
      var entry = src[i]
      if (!entry || !entry.id) continue
      if (!nextItems[entry.id]) nextOrder.push(entry.id)
      var prior = nextItems[entry.id] || {}
      var merged = {}
      for (var k in prior) merged[k] = prior[k]
      for (var k2 in entry) merged[k2] = entry[k2]
      merged.id = entry.id
      nextItems[entry.id] = merged
    }
  }

  if (!nextItems.root) {
    nextItems.root = { id: "root", parent: "", kind: "menu", icon: "", iconFont: "", label: (typeof rootLabel === "string" && rootLabel) ? rootLabel : "Go", title: "", target: "", description: "", aliases: [], searchTerms: [], when: "", checked: "", disabled: "", action: "", provider: "", alt: "", important: false }
    nextOrder.unshift("root")
  }
  for (var k3 = 0; k3 < nextOrder.length; k3++) nextItems[nextOrder[k3]].order = k3

  return {
    items: nextItems,
    itemOrder: nextOrder
  }
}

// Both merges below return fresh items/itemOrder objects for the caller to
// assign in one go. They must never write into the maps they are handed: those
// live in QML `var` properties, and an in-place write into such an object is
// occasionally dropped by the engine — the key lands with an undefined value.
// A lost write used to leave an id in itemOrder with no item behind it, and
// the next merge then kept that orphan and appended a second row for the same
// app, so the launcher listed it twice (and again on every later rescan).

// Swaps every app row for the current set. Rows keep the order they arrive in;
// ids already claimed (including duplicate desktop ids) are listed once.
function mergeAppRows(items, itemOrder, appRows) {
  var source = items || ({})
  var order = Array.isArray(itemOrder) ? itemOrder : []
  var rows = Array.isArray(appRows) ? appRows : []
  var nextItems = ({})
  var nextOrder = []

  for (var i = 0; i < order.length; i++) {
    var id = order[i]
    var existing = source[id]
    // Orphans (an id with no item) are dropped rather than carried forward,
    // so a single lost write cannot compound into a duplicate row.
    if (!existing || existing.kind === "app") continue
    nextItems[id] = existing
    nextOrder.push(id)
  }

  for (var j = 0; j < rows.length; j++) {
    var row = rows[j]
    if (!row || !row.id || nextItems[row.id]) continue
    row.order = nextOrder.length
    nextItems[row.id] = row
    nextOrder.push(row.id)
  }

  return { items: nextItems, itemOrder: nextOrder }
}

// Swaps the rows one provider contributed, leaving every other item untouched.
// Rows carry the id of the submenu that produced them, so a provider that runs
// again drops its previous batch — a plugin that was just enabled disappears
// from the Enable list — without disturbing static children declared in JSONC.
function swapProviderRows(items, itemOrder, menuId, rows) {
  var source = items || ({})
  var order = Array.isArray(itemOrder) ? itemOrder : []
  var incoming = Array.isArray(rows) ? rows : []
  var nextItems = ({})
  var nextOrder = []

  for (var i = 0; i < order.length; i++) {
    var id = order[i]
    var existing = source[id]
    if (!existing || existing.providerMenu === menuId) continue
    nextItems[id] = existing
    nextOrder.push(id)
  }

  for (var j = 0; j < incoming.length; j++) {
    var row = incoming[j]
    if (!row || !row.id || nextItems[row.id]) continue
    row.providerMenu = menuId
    row.order = nextOrder.length
    nextItems[row.id] = row
    nextOrder.push(row.id)
  }

  return { items: nextItems, itemOrder: nextOrder }
}

function item(items, id) {
  return items && items[id] ? items[id] : null
}

// Routes may name a real id (`system`, `setup.power`) or an alias declared in
// JSONC (`power-menu`, `settings`). An exact id beats any alias, and app rows
// are never routable: their aliases carry .desktop Keywords and GenericName
// for search, so an installed application could otherwise shadow a menu route
// (htop ships `Keywords=system;...`). Unknown strings fall through as the
// literal input so misspellings still attempt to open that id.
function resolveRoute(items, itemOrder, input) {
  var raw = String(input || "").toLowerCase().replace(/_/g, "-")
  if (!raw || raw === "go" || raw === "menu") return "root"
  if (item(items, raw)) return raw
  var order = Array.isArray(itemOrder) ? itemOrder : []
  for (var i = 0; i < order.length; i++) {
    var entry = item(items, order[i])
    if (!entry || entry.kind === "app" || !entry.aliases) continue
    for (var j = 0; j < entry.aliases.length; j++) {
      var alias = String(entry.aliases[j] || "").toLowerCase().replace(/_/g, "-")
      if (alias === raw) return entry.id
    }
  }
  return raw
}

function slugify(value) {
  return String(value || "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "item"
}

function depthFor(items, id) {
  var depth = 0
  var current = item(items, id)
  var guard = 0

  while (current && current.parent && current.parent !== "root" && guard < 32) {
    depth += 1
    current = item(items, current.parent)
    guard += 1
  }

  return depth
}

function pathFor(items, id) {
  var labels = []
  var current = item(items, id)
  var guard = 0

  while (current && current.id !== "root" && guard < 32) {
    labels.unshift(current.label)
    current = item(items, current.parent)
    guard += 1
  }

  return labels.join(" › ")
}

function parentPathFor(items, id) {
  var entry = item(items, id)
  if (!entry || !entry.parent || entry.parent === "root") return ""
  return pathFor(items, entry.parent)
}

function isDescendantOf(items, id, ancestorId) {
  if (ancestorId === "root") return id !== "root"

  var current = item(items, id)
  var guard = 0
  while (current && current.parent && guard < 32) {
    if (current.parent === ancestorId) return true
    current = item(items, current.parent)
    guard += 1
  }

  return false
}

function childCount(items, itemOrder, id) {
  var count = 0
  var order = Array.isArray(itemOrder) ? itemOrder : []
  for (var i = 0; i < order.length; i++) {
    var entry = item(items, order[i])
    if (entry && entry.parent === id) count += 1
  }
  return count
}

// `alt:` names another action entry that stands in for this row while
// Alt is held: Reboot becomes Reboot to BIOS. The stand-in is an ordinary
// entry, so it translates, searches, and routes like any other; it is only
// kept out of its submenu's list, where it would duplicate the row it
// replaces. A stand-in whose `when:` fails, or whose `disabled:` succeeds,
// leaves the row as it is.
function altVariant(items, whenResults, disabledResults, entry) {
  if (!entry || !entry.alt) return null
  var variant = item(items, entry.alt)
  if (!variant || variant.kind !== "action") return null
  if (variant.when && whenResults && whenResults[variant.id] === false) return null
  if (isDisabled(disabledResults, variant)) return null
  return variant
}

// Only an action can stand in, so a reference to anything else (a submenu,
// a missing id) hides nothing.
function altVariantIds(items, itemOrder) {
  var ids = {}
  var order = Array.isArray(itemOrder) ? itemOrder : []
  for (var i = 0; i < order.length; i++) {
    var entry = item(items, order[i])
    var variant = entry && entry.alt ? item(items, entry.alt) : null
    if (variant && variant.kind === "action") ids[variant.id] = true
  }
  return ids
}

function isVisible(items, itemOrder, whenResults, entry, depth) {
  if (!entry) return false
  if (entry.when && whenResults && whenResults[entry.id] === false) return false
  if (entry.kind !== "menu" && entry.kind !== "link") return true
  if (entry.provider) return true

  var guard = depth || 0
  if (guard >= 32) return false

  var target = entry.kind === "link" ? entry.target : entry.id
  var order = Array.isArray(itemOrder) ? itemOrder : []
  for (var i = 0; i < order.length; i++) {
    var child = item(items, order[i])
    if (child && child.parent === target && isVisible(items, itemOrder, whenResults, child, guard + 1)) return true
  }

  return false
}

// A `disabled:` row stays listed but goes dim and unselectable. The
// Install submenus use it so software already on the machine reads as
// installed rather than disappearing from the list it was installed from.
function isDisabled(disabledResults, entry) {
  if (!entry || !entry.disabled) return false
  return !!(disabledResults && disabledResults[entry.id])
}

// A disabled row is software you already have, which is the same thing the ✓
// says everywhere else in the menu, so it earns the same marker.
function labelFor(entry, checkedResults, disabledResults) {
  if (!entry) return ""
  var marked = (entry.checked && checkedResults && checkedResults[entry.id]) || isDisabled(disabledResults, entry)
  return marked ? entry.label + " ✓" : entry.label
}

function searchableToken(value) {
  return String(value || "").replace(/[._-]+/g, " ")
}

function leafIdFor(id) {
  var parts = String(id || "").split(".")
  return parts.length > 0 ? parts[parts.length - 1] : id
}

function snapshotTitleParts(title) {
  var match = /^(Snapshot [0-9]+) \((.+)\)$/.exec(title)
  if (!match) return [title, ""]
  var separator = match[2].lastIndexOf(" · ")
  if (separator < 0) return [match[1], match[2]]
  return [match[1], match[2].slice(separator + 3) + " · " + match[2].slice(0, separator)]
}

function nameSearchText(entry) {
  if (!entry) return ""
  var aliases = []
  var values = (Array.isArray(entry.aliases) ? entry.aliases : []).concat(Array.isArray(entry.searchTerms) ? entry.searchTerms : [])
  for (var i = 0; i < values.length; i++) aliases.push(searchableToken(values[i]))
  return [entry.label, entry.snapshotTitle || "", searchableToken(leafIdFor(entry.id)), aliases.join(" ")].join(" ").toLowerCase()
}

function termInSearchWords(term, text) {
  var words = String(text || "").toLowerCase().split(/\s+/)
  for (var i = 0; i < words.length; i++) {
    if (words[i] === term) return true
  }
  return false
}

function termPrefixesWord(term, text) {
  if (!term) return false
  var words = String(text || "").toLowerCase().split(/\s+/)
  for (var i = 0; i < words.length; i++) {
    if (words[i].indexOf(term) === 0) return true
  }
  return false
}

function descriptionTextMatches(query, text) {
  var terms = String(query || "").toLowerCase().trim().split(/\s+/)
  for (var i = 0; i < terms.length; i++) {
    if (terms[i] && !termInSearchWords(terms[i], text)) return false
  }
  return true
}

function isWordBoundary(text, index) {
  if (index <= 0) return true
  var prev = text.charAt(index - 1)
  return prev === " " || prev === "-" || prev === "_" || prev === "." || prev === "/" || prev === "›"
}

// Fast subsequence fuzzy matcher. Returns a positive quality score (higher is
// better) when every character of `needle` appears in order in `haystack`, or
// -1 when it does not match.
function fuzzyScore(needle, haystack) {
  if (!needle || !haystack) return -1
  if (needle.length > haystack.length) return -1
  var nLen = needle.length
  var hLen = haystack.length
  var nIdx = 0
  var score = 0
  var streak = 0
  var firstMatch = -1
  var lastMatch = -1

  for (var hIdx = 0; hIdx < hLen && nIdx < nLen; hIdx++) {
    if (haystack.charAt(hIdx) === needle.charAt(nIdx)) {
      if (firstMatch < 0) firstMatch = hIdx
      var bonus = 10
      if (isWordBoundary(haystack, hIdx)) bonus += 14
      if (lastMatch === hIdx - 1) {
        streak += 1
        bonus += Math.min(20, streak * 6)
      } else {
        streak = 0
        if (lastMatch >= 0) score -= Math.min(10, hIdx - lastMatch - 1)
      }
      if (hIdx === 0) bonus += 8
      score += bonus
      lastMatch = hIdx
      nIdx += 1
    }
  }

  if (nIdx !== nLen) return -1
  // Prefer tighter spans and matches near the start of the text.
  score -= Math.min(24, firstMatch * 1.2)
  score -= Math.min(18, Math.max(0, hLen - nLen) * 0.25)
  return Math.max(1, Math.round(score))
}

function matchesQuery(entry, query, visible) {
  if (!entry || entry.id === "root") return false
  if (!visible) return false

  var trimmed = String(query || "").toLowerCase().trim()
  if (!trimmed) return true
  var nameText = nameSearchText(entry)
  var descriptionText = String(entry.description || "").toLowerCase()
  var terms = trimmed.split(/\s+/)

  for (var i = 0; i < terms.length; i++) {
    var term = terms[i]
    if (!term) continue
    if (nameText.indexOf(term) >= 0) continue
    if (termInSearchWords(term, descriptionText)) continue
    // Allow subsequence fuzzy matching for terms of 2+ characters.
    if (term.length >= 2 && fuzzyScore(term, nameText) > 0) continue
    return false
  }

  return true
}

function searchScore(items, entry, query, frecency) {
  var needle = String(query || "").toLowerCase().trim()
  var label = entry.label.toLowerCase()
  var nameText = nameSearchText(entry)
  var descriptionText = String(entry.description || "").toLowerCase()
  var score = 85

  if (label === needle) score = entry.parent === "root" ? 2 : 0
  // An installed app whose name contains the query as a whole word ("zen"
  // for Zen Browser) beats exact-labeled menu entries like Install > Zen.
  else if (entry.kind === "app" && label.split(/\s+/).indexOf(needle) >= 0) score = 0
  else if (label.indexOf(needle) === 0) score = 10
  // "chro" in "Google Chrome" is a word prefix, not a label prefix, so it
  // would otherwise score as a contains-match and lose to Setup > Chrome.
  // Just under a label prefix, so "vi" still puts Vim above Document Viewer.
  else if (entry.kind === "app" && termPrefixesWord(needle, label)) score = 12
  else if (termPrefixesWord(needle, label)) score = 20
  else if (label.indexOf(needle) >= 0) score = 30
  else if (nameText.indexOf(needle) >= 0) score = 40
  else if (descriptionTextMatches(needle, descriptionText)) score = 60
  else {
    var compact = needle.replace(/\s+/g, "")
    var fLabel = fuzzyScore(compact, label)
    if (fLabel > 0) score = 70 - Math.min(25, Math.round(fLabel / 4))
    else {
      var fName = fuzzyScore(compact, nameText)
      if (fName > 0) score = 80 - Math.min(20, Math.round(fName / 5))
    }
  }

  // App rows sort after all menu items, so they lose the tiebreak below to an
  // equal match. Outrank those, but stay inside the tier so better ones win.
  if (entry.kind === "app") score -= 5

  // An important entry wins ties with equal matches, never a better match.
  if (entry.important) score -= 1

  // Frecency nudges popular items decisively upward within and just across
  // neighboring tiers without burying an exact match under a weak fuzzy hit.
  var fBonus = Math.min(18, Number(frecency) || 0)

  // Within a tier, a shallower entry wins ("abou" finds System > About before
  // Appearance > Branding > About); at equal depth a submenu beats an action.
  var opensMenu = entry.kind === "menu" || entry.kind === "link"
  return Math.round(score - fBonus * 0.4) * 10000000 + depthFor(items, entry.id) * 100000 + (opensMenu ? 0 : 50000) + entry.order
}

// ----------------------------------------------------------------- frecency

var FRECENCY_HALF_LIFE_DAYS = 14

function isSafeFrecencyKey(id) {
  return typeof id === "string" && id.length > 0 && id !== "__proto__" && id !== "constructor" && id !== "prototype"
}

function parseFrecency(raw) {
  try {
    var parsed = JSON.parse(raw || "{}")
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return ({})
    var out = ({})
    var keys = Object.keys(parsed)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (!isSafeFrecencyKey(k)) continue
      var rec = parsed[k]
      if (!rec || typeof rec !== "object") continue
      var count = Number(rec.count)
      var last = Number(rec.last)
      if (!isFinite(count) || count <= 0 || !isFinite(last) || last < 0) continue
      out[k] = { count: count, last: last }
    }
    return out
  } catch (e) {
    return ({})
  }
}

function frecencyScore(store, id, nowMs) {
  if (!store || !isSafeFrecencyKey(id) || !Object.prototype.hasOwnProperty.call(store, id)) return 0
  var rec = store[id]
  if (!rec || typeof rec !== "object") return 0
  var count = Number(rec.count) || 0
  var last = Number(rec.last) || 0
  if (count <= 0) return 0
  var ageDays = Math.max(0, ((nowMs || Date.now()) - last) / 86400000)
  var decay = Math.pow(0.5, ageDays / FRECENCY_HALF_LIFE_DAYS)
  var recency = ageDays < 0.04 ? 6 : (ageDays < 1 ? 3 : (ageDays < 7 ? 1.5 : 0))
  return (Math.log(1 + count) * 6 + recency) * (0.35 + 0.65 * decay)
}

function recordFrecency(store, id, nowMs) {
  var next = ({})
  var src = store && typeof store === "object" ? store : ({})
  var now = nowMs || Date.now()
  var keys = Object.keys(src)
  for (var i = 0; i < keys.length; i++) {
    var k = keys[i]
    if (!isSafeFrecencyKey(k)) continue
    if (src[k] && typeof src[k] === "object") {
      next[k] = { count: Number(src[k].count) || 0, last: Number(src[k].last) || 0 }
    }
  }
  if (!isSafeFrecencyKey(id)) return next
  var prev = Object.prototype.hasOwnProperty.call(next, id) ? next[id] : null
  if (prev) {
    // Decay old counts gently on write so dormant items fade over time.
    var ageDays = Math.max(0, (now - prev.last) / 86400000)
    var decayed = prev.count * Math.pow(0.5, ageDays / 45)
    next[id] = { count: Number((decayed + 1).toFixed(3)), last: now }
  } else {
    next[id] = { count: 1, last: now }
  }
  return pruneFrecency(next, 200, now)
}

function pruneFrecency(store, maxEntries, nowMs) {
  var keys = Object.keys(store || {})
  if (keys.length <= maxEntries) return store
  keys.sort(function(a, b) {
    return frecencyScore(store, b, nowMs) - frecencyScore(store, a, nowMs)
  })
  var trimmed = ({})
  for (var i = 0; i < maxEntries; i++) trimmed[keys[i]] = store[keys[i]]
  return trimmed
}

function topFrecencyIds(store, limit, nowMs) {
  var keys = Object.keys(store || {})
  if (keys.length === 0) return []
  keys.sort(function(a, b) {
    return frecencyScore(store, b, nowMs) - frecencyScore(store, a, nowMs)
  })
  return keys.slice(0, limit || 5)
}

// ------------------------------------------------------------ shortcut badges

function shortChord(raw) {
  return String(raw || "")
    .replace(/\s+/g, " ")
    .replace(/^\s+|\s+$/g, "")
    .replace(/ESCAPE/g, "ESC")
    .replace(/RETURN/g, "RET")
    .replace(/SUPER SHIFT CTRL/g, "S+⇧+⌃")
    .replace(/SUPER CTRL ALT/g, "S+⌃+⌥")
    .replace(/SUPER SHIFT/g, "S+⇧")
    .replace(/SUPER CTRL/g, "S+⌃")
    .replace(/SUPER ALT/g, "S+⌥")
    .replace(/CTRL ALT/g, "⌃+⌥")
    .replace(/SUPER \+ /g, "S+")
    .replace(/ \+ /g, "+")
    .replace(/\s+\/\s+.*/, "")
}

function buildShortcutMap(keybindingsEntries) {
  var byRoute = ({})
  var byPanel = ({})
  var byCmd = ({})
  var list = Array.isArray(keybindingsEntries) ? keybindingsEntries : []

  function store(map, key, chord) {
    if (!key || !chord) return
    if (!map[key] || chord.length < map[key].length) map[key] = chord
  }

  for (var i = 0; i < list.length; i++) {
    var rec = list[i]
    if (!rec || !rec.label) continue
    var arrow = rec.label.indexOf("→")
    if (arrow < 0) continue
    var chord = shortChord(rec.label.slice(0, arrow))
    if (!chord) continue
    var dispatcher = String(rec.dispatcher || "")
    var arg = String(rec.arg || "").trim()

    if (dispatcher === "lua") {
      var menuMatch = /omarchy:menu\.([A-Za-z0-9._-]+)/.exec(arg)
      if (menuMatch) {
        store(byRoute, menuMatch[1], chord)
        continue
      }
      var panelMatch = /omarchy:panel\.([A-Za-z0-9._-]+)/.exec(arg)
      if (panelMatch) {
        store(byPanel, panelMatch[1], chord)
        continue
      }
    } else if (dispatcher === "exec" && arg) {
      store(byCmd, arg, chord)
    }
  }

  return { byRoute: byRoute, byPanel: byPanel, byCmd: byCmd }
}

function shortcutForEntry(shortcutMap, entry) {
  if (!shortcutMap || !entry) return ""
  if (entry.kind === "menu" || entry.kind === "link") {
    var route = entry.kind === "link" ? entry.target : entry.id
    if (shortcutMap.byRoute[route]) return shortcutMap.byRoute[route]
    if (entry.aliases) {
      for (var i = 0; i < entry.aliases.length; i++) {
        if (shortcutMap.byRoute[entry.aliases[i]]) return shortcutMap.byRoute[entry.aliases[i]]
      }
    }
    return ""
  }
  var action = String(entry.action || "").trim()
  if (!action) return ""
  if (shortcutMap.byCmd[action]) return shortcutMap.byCmd[action]
  var summon = summonAction(action)
  if (summon && shortcutMap.byPanel[summon.id]) return shortcutMap.byPanel[summon.id]
  return ""
}

// -------------------------------------------------------------- quick tools

function formatNumber(value) {
  if (typeof value !== "number" || !isFinite(value)) return ""
  var rounded = Math.abs(value) < 1e-12 ? 0 : value
  var raw
  if (Math.abs(rounded) >= 1e12 || (rounded !== 0 && Math.abs(rounded) < 1e-6)) {
    raw = rounded.toExponential(6).replace(/\.?0+e/, "e")
  } else {
    raw = Number(rounded.toPrecision(12)).toString()
  }
  var parts = raw.split(".")
  if (parts[0].indexOf("e") < 0) {
    parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  }
  return parts.join(".")
}

function formatRawNumber(value) {
  if (typeof value !== "number" || !isFinite(value)) return ""
  var rounded = Math.abs(value) < 1e-12 ? 0 : value
  if (Math.abs(rounded) >= 1e12 || (rounded !== 0 && Math.abs(rounded) < 1e-6)) {
    return rounded.toExponential(6).replace(/\.?0+e/, "e")
  }
  return Number(rounded.toPrecision(12)).toString()
}

var MATH_FUNCS = {
  sqrt: Math.sqrt,
  abs: Math.abs,
  round: Math.round,
  floor: Math.floor,
  ceil: Math.ceil,
  sin: Math.sin,
  cos: Math.cos,
  tan: Math.tan,
  asin: Math.asin,
  acos: Math.acos,
  atan: Math.atan,
  log: function(x) { return Math.log(x) / Math.LN10 },
  log10: function(x) { return Math.log(x) / Math.LN10 },
  ln: Math.log,
  exp: Math.exp,
  min: Math.min,
  max: Math.max,
  pow: Math.pow
}

function tokenizeMath(input) {
  var tokens = []
  var i = 0
  var s = String(input || "")
  while (i < s.length) {
    var ch = s.charAt(i)
    if (/\s/.test(ch)) { i += 1; continue }
    if ((ch >= "0" && ch <= "9") || (ch === "." && i + 1 < s.length && s.charAt(i + 1) >= "0" && s.charAt(i + 1) <= "9")) {
      var start = i
      while (i < s.length && ((s.charAt(i) >= "0" && s.charAt(i) <= "9") || s.charAt(i) === ".")) i += 1
      if (i < s.length && (s.charAt(i) === "e" || s.charAt(i) === "E")) {
        var expStart = i
        i += 1
        if (i < s.length && (s.charAt(i) === "+" || s.charAt(i) === "-")) i += 1
        var hasDigit = false
        while (i < s.length && s.charAt(i) >= "0" && s.charAt(i) <= "9") { hasDigit = true; i += 1 }
        if (!hasDigit) i = expStart
      }
      var num = Number(s.slice(start, i))
      if (!isFinite(num)) return null
      tokens.push({ type: "num", value: num })
      continue
    }
    if ((ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z")) {
      var idStart = i
      while (i < s.length && /[A-Za-z0-9]/.test(s.charAt(i))) i += 1
      tokens.push({ type: "id", value: s.slice(idStart, i).toLowerCase() })
      continue
    }
    if (ch === "*" && s.charAt(i + 1) === "*") {
      tokens.push({ type: "op", value: "^" })
      i += 2
      continue
    }
    if ("+-*/%^(),".indexOf(ch) >= 0) {
      tokens.push({ type: ch === "(" || ch === ")" || ch === "," ? ch : "op", value: ch })
      i += 1
      continue
    }
    return null
  }
  return tokens
}

// Safe recursive-descent arithmetic evaluator (never uses eval/Function).
function evaluateMath(rawQuery) {
  var raw = String(rawQuery || "").trim()
  if (!raw) return null
  var forced = raw.charAt(0) === "="
  if (forced) raw = raw.slice(1).trim()
  if (!raw) return null

  // Natural percentage phrases: "15% of 200", "200 + 10%", "200 - 15%"
  var ofMatch = /^([+-]?\d+(?:\.\d+)?)\s*%\s+of\s+([+-]?\d+(?:\.\d+)?)$/i.exec(raw)
  if (ofMatch) {
    var pct = Number(ofMatch[1])
    var base = Number(ofMatch[2])
    var ofVal = (pct / 100) * base
    return {
      value: ofVal,
      display: formatNumber(ofVal),
      raw: formatRawNumber(ofVal),
      expr: pct + "% of " + base
    }
  }
  var relPctMatch = /^([+-]?\d+(?:\.\d+)?)\s*([+-])\s*(\d+(?:\.\d+)?)\s*%$/.exec(raw)
  if (relPctMatch) {
    var a = Number(relPctMatch[1])
    var op = relPctMatch[2]
    var p = Number(relPctMatch[3])
    var rVal = op === "+" ? a * (1 + p / 100) : a * (1 - p / 100)
    return {
      value: rVal,
      display: formatNumber(rVal),
      raw: formatRawNumber(rVal),
      expr: a + " " + op + " " + p + "%"
    }
  }

  // Replace display symbols cleanly.
  raw = raw.replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-")

  // Avoid treating plain numbers, single letters ("e"), or hex/binary as math
  // unless forced with `=`.
  if (!forced && !/[+\-*/%^()]/.test(raw)) return null
  if (!forced && /^0[xXbBoO][0-9a-fA-F]+$/.test(raw)) return null

  var tokens = tokenizeMath(raw)
  if (!tokens || tokens.length === 0) return null

  var hasNumber = false
  var hasOpOrFn = forced
  for (var t = 0; t < tokens.length; t++) {
    if (tokens[t].type === "num" || (tokens[t].type === "id" && (tokens[t].value === "pi" || tokens[t].value === "e"))) hasNumber = true
    if (tokens[t].type === "op" || (tokens[t].type === "id" && MATH_FUNCS[tokens[t].value])) hasOpOrFn = true
  }
  if (!hasNumber || !hasOpOrFn) return null

  var pos = 0
  var depth = 0
  var maxDepth = 48
  function peek() { return pos < tokens.length ? tokens[pos] : null }
  function consume() { var tok = tokens[pos]; pos += 1; return tok }
  function enter() { depth += 1; if (depth > maxDepth) throw new Error("depth") }
  function leave() { depth -= 1 }

  function parseExpr() {
    enter()
    try {
      var left = parseTerm()
      while (peek() && peek().type === "op" && (peek().value === "+" || peek().value === "-")) {
        var op = consume().value
        var right = parseTerm()
        left = op === "+" ? left + right : left - right
      }
      return left
    } finally {
      leave()
    }
  }

  function parseTerm() {
    var left = parsePower()
    while (peek() && peek().type === "op" && (peek().value === "*" || peek().value === "/" || peek().value === "%")) {
      var op = consume().value
      var right = parsePower()
      if (op === "*") left = left * right
      else if (op === "/") {
        if (right === 0) throw new Error("div0")
        left = left / right
      } else {
        if (right === 0) throw new Error("mod0")
        left = left % right
      }
    }
    return left
  }

  function parsePower() {
    var left = parseUnary()
    if (peek() && peek().type === "op" && peek().value === "^") {
      consume()
      enter()
      try {
        var right = parsePower()
        return Math.pow(left, right)
      } finally {
        leave()
      }
    }
    return left
  }

  function parseUnary() {
    if (peek() && peek().type === "op" && (peek().value === "+" || peek().value === "-")) {
      var op = consume().value
      enter()
      try {
        var val = parseUnary()
        return op === "-" ? -val : val
      } finally {
        leave()
      }
    }
    return parsePrimary()
  }

  function parsePrimary() {
    var tok = peek()
    if (!tok) throw new Error("eof")
    if (tok.type === "num") { consume(); return tok.value }
    if (tok.type === "(") {
      consume()
      var inside = parseExpr()
      if (!peek() || peek().type !== ")") throw new Error("paren")
      consume()
      return inside
    }
    if (tok.type === "id") {
      consume()
      if (tok.value === "pi") return Math.PI
      if (tok.value === "e") return Math.E
      var fn = MATH_FUNCS[tok.value]
      if (!fn || !peek() || peek().type !== "(") throw new Error("fn")
      consume()
      var args = []
      if (peek() && peek().type !== ")") {
        args.push(parseExpr())
        while (peek() && peek().type === ",") {
          consume()
          args.push(parseExpr())
        }
      }
      if (!peek() || peek().type !== ")") throw new Error("paren")
      consume()
      return fn.apply(null, args)
    }
    throw new Error("tok")
  }

  try {
    var value = parseExpr()
    if (pos !== tokens.length || typeof value !== "number" || !isFinite(value)) return null
    return {
      value: value,
      display: formatNumber(value),
      raw: formatRawNumber(value),
      expr: raw
    }
  } catch (e) {
    return null
  }
}

var UNIT_DEFS = {
  // Length (meters)
  mm: { g: "len", f: 0.001, l: "mm" },
  cm: { g: "len", f: 0.01, l: "cm" },
  m: { g: "len", f: 1, l: "m" },
  km: { g: "len", f: 1000, l: "km" },
  in: { g: "len", f: 0.0254, l: "in" },
  inch: { g: "len", f: 0.0254, l: "in" },
  inches: { g: "len", f: 0.0254, l: "in" },
  ft: { g: "len", f: 0.3048, l: "ft" },
  foot: { g: "len", f: 0.3048, l: "ft" },
  feet: { g: "len", f: 0.3048, l: "ft" },
  yd: { g: "len", f: 0.9144, l: "yd" },
  mi: { g: "len", f: 1609.344, l: "mi" },
  mile: { g: "len", f: 1609.344, l: "mi" },
  miles: { g: "len", f: 1609.344, l: "mi" },
  // Mass (grams)
  mg: { g: "mass", f: 0.001, l: "mg" },
  g: { g: "mass", f: 1, l: "g" },
  kg: { g: "mass", f: 1000, l: "kg" },
  oz: { g: "mass", f: 28.349523125, l: "oz" },
  lb: { g: "mass", f: 453.59237, l: "lb" },
  lbs: { g: "mass", f: 453.59237, l: "lb" },
  // Data (bytes)
  b: { g: "data", f: 1, l: "B" },
  kb: { g: "data", f: 1000, l: "KB" },
  mb: { g: "data", f: 1e6, l: "MB" },
  gb: { g: "data", f: 1e9, l: "GB" },
  tb: { g: "data", f: 1e12, l: "TB" },
  kib: { g: "data", f: 1024, l: "KiB" },
  mib: { g: "data", f: 1048576, l: "MiB" },
  gib: { g: "data", f: 1073741824, l: "GiB" },
  tib: { g: "data", f: 1099511627776, l: "TiB" },
  // Time (seconds)
  ms: { g: "time", f: 0.001, l: "ms" },
  s: { g: "time", f: 1, l: "s" },
  sec: { g: "time", f: 1, l: "s" },
  secs: { g: "time", f: 1, l: "s" },
  min: { g: "time", f: 60, l: "min" },
  mins: { g: "time", f: 60, l: "min" },
  h: { g: "time", f: 3600, l: "h" },
  hr: { g: "time", f: 3600, l: "h" },
  hrs: { g: "time", f: 3600, l: "h" },
  d: { g: "time", f: 86400, l: "d" },
  day: { g: "time", f: 86400, l: "d" },
  days: { g: "time", f: 86400, l: "d" },
  wk: { g: "time", f: 604800, l: "wk" },
  // Temperature
  c: { g: "temp", l: "°C" },
  f: { g: "temp", l: "°F" },
  k: { g: "temp", l: "K" }
}

function convertTemp(value, from, to) {
  var c = value
  if (from === "f") c = (value - 32) * (5 / 9)
  else if (from === "k") c = value - 273.15
  if (to === "f") return c * (9 / 5) + 32
  if (to === "k") return c + 273.15
  return c
}

function evaluateUnitConversion(rawQuery) {
  var raw = String(rawQuery || "").trim()
  if (!raw) return null

  // Number base conversions: "0xff", "0b1010", "255 to hex", "255 to bin"
  var hexLit = /^0x([0-9a-fA-F]+)$/.exec(raw)
  if (hexLit) {
    var hv = parseInt(hexLit[1], 16)
    if (!isFinite(hv) || Math.abs(hv) > 9007199254740991) return null
    return { display: String(hv), raw: String(hv), detail: "0x" + hexLit[1].toLowerCase() + " → decimal · Enter to copy" }
  }
  var binLit = /^0b([01]+)$/.exec(raw)
  if (binLit) {
    var bv = parseInt(binLit[1], 2)
    if (!isFinite(bv) || Math.abs(bv) > 9007199254740991) return null
    return { display: String(bv), raw: String(bv), detail: "0b" + binLit[1] + " → decimal · Enter to copy" }
  }
  var baseMatch = /^(-?\d+)\s+(?:to|in)\s+(hex|bin|oct|dec)$/i.exec(raw)
  if (baseMatch) {
    var n = parseInt(baseMatch[1], 10)
    if (!isFinite(n) || Math.abs(n) > 9007199254740991) return null
    var base = baseMatch[2].toLowerCase()
    var out = base === "hex" ? "0x" + n.toString(16) : (base === "bin" ? "0b" + n.toString(2) : (base === "oct" ? "0o" + n.toString(8) : String(n)))
    return { display: out, raw: out, detail: n + " → " + base + " · Enter to copy" }
  }

  var match = /^([+-]?\d+(?:\.\d+)?)\s*°?([a-zA-Z]+)\s+(?:to|in|->)\s+°?([a-zA-Z]+)$/.exec(raw)
  if (!match) return null
  var amount = Number(match[1])
  var fromKey = match[2].toLowerCase()
  var toKey = match[3].toLowerCase()
  var from = UNIT_DEFS[fromKey]
  var to = UNIT_DEFS[toKey]
  if (!from || !to || from.g !== to.g || from.l === to.l) return null

  var converted = from.g === "temp"
    ? convertTemp(amount, fromKey, toKey)
    : (amount * from.f) / to.f
  var formatted = formatNumber(converted)
  var rawOut = formatRawNumber(converted)
  return {
    display: formatted + " " + to.l,
    raw: rawOut,
    detail: formatNumber(amount) + " " + from.l + " → " + to.l + " · Enter to copy"
  }
}

var COMMON_WEB_TLDS = {
  com: 1, org: 1, net: 1, io: 1, dev: 1, app: 1, ai: 1, co: 1, me: 1,
  gov: 1, edu: 1, info: 1, xyz: 1, land: 1, gg: 1, tv: 1, sh: 1,
  uk: 1, de: 1, in: 1, jp: 1, ca: 1, au: 1, fr: 1, nl: 1, ch: 1,
  se: 1, no: 1, eu: 1, us: 1, wiki: 1, cloud: 1, site: 1, page: 1,
  tech: 1, fm: 1, ly: 1, to: 1, so: 1, cc: 1, gl: 1, ml: 1
}

function normalizeUrl(rawQuery) {
  var raw = String(rawQuery || "").trim()
  if (!raw || /\s/.test(raw)) return ""
  if (/^https?:\/\/[^\s]+$/i.test(raw)) return raw
  if (/^localhost(?::\d{1,5})?(?:\/[^\s]*)?$/i.test(raw)) return "http://" + raw
  if (/^[a-z0-9-]+(?:\.[a-z0-9-]+)+(?:\/[^\s]*)?$/i.test(raw)) {
    var host = raw.split("/")[0].split(":")[0]
    var tld = host.split(".").pop().toLowerCase()
    if (Object.prototype.hasOwnProperty.call(COMMON_WEB_TLDS, tld)) return "https://" + raw
  }
  return ""
}

function makeToolRow(id, icon, label, detail, toolKind, toolPayload, shortcut) {
  return {
    itemId: id,
    disabled: false,
    kind: "tool",
    icon: icon,
    iconFont: "",
    appIcon: "",
    appId: "",
    label: label,
    target: toolKind,
    detail: detail,
    path: "",
    childCount: 0,
    action: toolPayload,
    provider: "",
    score: -1000000000,
    section: "tools",
    shortcut: shortcut || "",
    toolKind: toolKind
  }
}

function evaluateQuickTools(rawQuery) {
  var raw = String(rawQuery || "").trim()
  if (!raw) return { rows: [], modeBadge: "" }
  var out = []

  // Shell command mode: `> <command>`
  if (raw.charAt(0) === ">") {
    var cmd = raw.slice(1).trim()
    if (cmd) {
      out.push(makeToolRow(
        "tool.shell.term",
        "",
        cmd,
        "Run in floating terminal",
        "shell-term",
        cmd,
        "RET"
      ))
      out.push(makeToolRow(
        "tool.shell.bg",
        "󱓞",
        cmd,
        "Run detached in background",
        "shell-bg",
        cmd,
        "Alt+RET"
      ))
    }
    return { rows: out, modeBadge: "SHELL" }
  }

  // Explicit web search mode: `? <query>`
  if (raw.charAt(0) === "?") {
    var q = raw.slice(1).trim()
    if (q) {
      out.push(makeToolRow(
        "tool.web.google",
        "󰖟",
        "Search Google: " + q,
        "Open in default browser",
        "url",
        "https://www.google.com/search?q=" + encodeURIComponent(q),
        "RET"
      ))
      out.push(makeToolRow(
        "tool.web.ddg",
        "󰍉",
        "Search DuckDuckGo: " + q,
        "Open in default browser",
        "url",
        "https://duckduckgo.com/?q=" + encodeURIComponent(q),
        ""
      ))
      out.push(makeToolRow(
        "tool.web.arch",
        "󰣇",
        "Search Arch Wiki: " + q,
        "wiki.archlinux.org",
        "url",
        "https://wiki.archlinux.org/index.php?search=" + encodeURIComponent(q),
        ""
      ))
    }
    return { rows: out, modeBadge: "WEB" }
  }

  // Unit & base conversion
  var conv = evaluateUnitConversion(raw)
  if (conv) {
    out.push(makeToolRow(
      "tool.conv",
      "󰑁",
      conv.display,
      conv.detail,
      "copy",
      conv.raw,
      "Copy"
    ))
    return { rows: out, modeBadge: "CONV" }
  }

  // Inline calculator
  var math = evaluateMath(raw)
  if (math) {
    out.push(makeToolRow(
      "tool.calc",
      "󰃬",
      "= " + math.display,
      math.expr + " · Enter to copy",
      "copy",
      math.raw,
      "Copy"
    ))
    return { rows: out, modeBadge: "CALC" }
  }

  // Direct URL opener
  var url = normalizeUrl(raw)
  if (url) {
    out.push(makeToolRow(
      "tool.url",
      "󰖟",
      "Open " + url,
      "Launch in default browser",
      "url",
      url,
      "RET"
    ))
    return { rows: out, modeBadge: "URL" }
  }

  return { rows: [], modeBadge: "" }
}

function webFallbackRows(rawQuery) {
  var q = String(rawQuery || "").trim()
  if (q.length < 2) return []
  return [
    makeToolRow(
      "tool.fallback.google",
      "󰖟",
      "Search Google for \"" + q + "\"",
      "Open web search in browser",
      "url",
      "https://www.google.com/search?q=" + encodeURIComponent(q),
      "WEB"
    ),
    makeToolRow(
      "tool.fallback.arch",
      "󰣇",
      "Search Arch Wiki for \"" + q + "\"",
      "wiki.archlinux.org",
      "url",
      "https://wiki.archlinux.org/index.php?search=" + encodeURIComponent(q),
      "WIKI"
    )
  ]
}

function displayRow(items, itemOrder, checkedResults, disabledResults, entry, detail, score, section, shortcut) {
  var target = entry.kind === "link" ? entry.target : entry.id
  return {
    itemId: entry.id,
    disabled: isDisabled(disabledResults, entry),
    kind: entry.kind,
    icon: entry.icon,
    iconFont: entry.iconFont || "",
    appIcon: entry.appIcon || "",
    appId: entry.appId || "",
    label: labelFor(entry, checkedResults, disabledResults),
    target: target,
    detail: detail || "",
    path: pathFor(items, entry.id),
    childCount: (entry.kind === "menu" || entry.kind === "link") ? childCount(items, itemOrder, target) : 0,
    action: entry.action || "",
    provider: entry.provider || "",
    score: score || 0,
    section: section || "",
    shortcut: shortcut || "",
    toolKind: ""
  }
}

// Commands a `checked:` expression reads a value out of. Every sibling row
// asks the same one -- Defaults > Browser has seven rows all comparing
// against `omarchy-default-browser` -- so the batch runs it once and the rows
// read the captured answer.
//
// The capture has to be eager. These are read inside `$(...)`, and a value
// cached while one expression runs lives in that subshell only, so a lazy
// memo never survives to the expression after it.
var GUARD_READERS = [
  "omarchy-bar background",
  "omarchy-bar get omarchy.power showPercentage",
  "omarchy-bar get omarchy.clock format",
  "omarchy-bar get omarchy.clock verticalFormat",
  "omarchy-bar position",
  "omarchy-boot-backend",
  "omarchy-channel-current",
  "omarchy-default-agent",
  "omarchy-default-browser",
  "omarchy-default-editor",
  "omarchy-default-terminal",
  "omarchy-default-dictation",
  "omarchy-dns",
  "omarchy-dock background",
  "omarchy-dock position",
  "omarchy-dock visibility",
  "omarchy-hyprland-corners",
  "omarchy-hyprland-window-transparency",
  "omarchy-hyprland-workspace-layout-default",
  "omarchy-region",
  "omarchy-shell notifications isDnd",
  "omarchy-toggle-nightlight --status"
]

// Package and command presence account for most of what the guards ask, and
// asked one at a time they are almost all fork: the shipped menu spends over
// a second on them. Answer them inside the guard process instead. These
// shadow the real commands for the batch only, so they have to agree with
// them everywhere, including for no arguments at all (present is true of
// nothing, missing is not).
//
// `pacman -Q` resolves a name through what installed packages provide, not
// just what they are called -- with gvim installed it reports `vim` as
// present -- so the set has to carry provides too, or `install.editor.vim`
// comes back and offers to install what is already there. A version
// constraint (`bash>=1`) is not a name any set can answer, so it goes to
// pacman itself; no shipped guard writes one.
//
// `pacman -Qi` wraps a long list across continuation lines whenever COLUMNS
// is set in the environment, which a login shell may well have done, so the
// parser follows the indented lines rather than reading the first one and
// dropping half of what is installed.
//
// Building the set is most of the batch's runtime (~75ms of `-Qi` over a
// thousand packages), yet it only changes when a transaction does. So it is
// kept in $XDG_RUNTIME_DIR, stamped with the local database directory's
// identity and change times: every install, removal and upgrade adds, removes
// or renames a `name-version` entry there, which moves them. A set is stored
// only from a build no transaction can have overlapped -- the same stamp
// before and after, and no db.lck at either end -- so a half-written database
// is never what gets remembered. The stamp and the set are read through one
// descriptor, so a writer replacing the file mid-read cannot pair one stamp
// with another set.
//
// A build that failed is used for this run, as before, but never stored:
// only when both queries succeed does it end with a `/` line, which no
// package name can contain.
//
// The database is wherever pacman.conf's DBPath puts it, so pacman-conf
// names the directory the stamp and lock are read from; one that cannot be
// named is never cached.
function guardPackageSnapshot() {
  var build = '{ set -o pipefail; pacman -Qq && LC_ALL=C pacman -Qi'
    + " | awk '/^[A-Za-z]/ { provides = ($0 ~ /^Provides/); sub(/^[^:]*: /, \"\") }"
    + ' provides && $0 != "None" { n = split($0, p, " ");'
    + ' for (i = 1; i <= n; i++) { sub(/[<>=].*/, "", p[i]); print p[i] } }\' && echo /; } 2>/dev/null'
  var stamp = 'stat -c "%d:%i:%.9Y:%.9Z" -- "$__omarchy_pkg_db/local" 2>/dev/null'

  return '__omarchy_pkg_db=${OMARCHY_PACMAN_DB_PATH:-$(pacman-conf DBPath 2>/dev/null)} || __omarchy_pkg_db=""\n'
    + '__omarchy_pkg_db=${__omarchy_pkg_db%/}\n'
    + '__omarchy_pkg_cache=${XDG_RUNTIME_DIR:+$XDG_RUNTIME_DIR/omarchy-menu-packages}\n'
    + '__omarchy_pkg_stamp=""\n'
    + '[[ -z $__omarchy_pkg_db ]] || __omarchy_pkg_stamp=$(' + stamp + ') || __omarchy_pkg_stamp=""\n'
    + '__omarchy_pkg_names=()\n'
    + 'if [[ -n $__omarchy_pkg_cache && -n $__omarchy_pkg_stamp ]]'
    + ' && { IFS= read -r __omarchy_pkg_line && [[ $__omarchy_pkg_line == "$__omarchy_pkg_stamp" ]]'
    + ' && mapfile -t __omarchy_pkg_names; } 2>/dev/null <"$__omarchy_pkg_cache"; then :\n'
    + 'else\n'
    + '  __omarchy_pkg_names=()\n'
    + '  [[ ! -e $__omarchy_pkg_db/db.lck ]] || __omarchy_pkg_stamp=""\n'
    + '  mapfile -t __omarchy_pkg_names < <(' + build + ')\n'
    + '  if ((${#__omarchy_pkg_names[@]})) && [[ ${__omarchy_pkg_names[-1]} == "/" ]]; then unset "__omarchy_pkg_names[-1]"; else __omarchy_pkg_stamp=""; fi\n'
    + '  if [[ -n $__omarchy_pkg_cache && -n $__omarchy_pkg_stamp && ! -e $__omarchy_pkg_db/db.lck ]]'
    + ' && [[ $(' + stamp + ') == "$__omarchy_pkg_stamp" ]]; then\n'
    + '    { printf "%s\\n" "$__omarchy_pkg_stamp" "${__omarchy_pkg_names[@]}" >"$__omarchy_pkg_cache.$$"'
    + ' && mv -f -- "$__omarchy_pkg_cache.$$" "$__omarchy_pkg_cache"; } 2>/dev/null'
    + ' || rm -f -- "$__omarchy_pkg_cache.$$" 2>/dev/null || :\n'
    + '  fi\n'
    + 'fi\n'
}

function guardHelpers() {
  return 'declare -A __omarchy_pkgs=()\n'
    + guardPackageSnapshot()
    + 'for __omarchy_pkg in "${__omarchy_pkg_names[@]}"; do __omarchy_pkgs[$__omarchy_pkg]=1; done\n'
    + '__omarchy_pkg_has() { [[ -n ${__omarchy_pkgs[$1]-} ]] && return 0; '
    + '[[ $1 == *[\\<\\>=]* ]] && { pacman -Q "$1" &>/dev/null; return; }; return 1; }\n'
    + 'omarchy-pkg-present() { local p; for p in "$@"; do __omarchy_pkg_has "$p" || return 1; done; return 0; }\n'
    + 'omarchy-pkg-missing() { local p; for p in "$@"; do __omarchy_pkg_has "$p" || return 0; done; return 1; }\n'
    + 'omarchy-cmd-present() { local c; for c in "$@"; do command -v "$c" &>/dev/null || return 1; done; return 0; }\n'
    + 'omarchy-cmd-missing() { local c; for c in "$@"; do command -v "$c" &>/dev/null || return 0; done; return 1; }\n'
}

// Substitute the captured answer into the expression rather than shadowing
// the reader with a function. `$(reader)` and the variable holding what it
// printed are interchangeable -- both strip trailing newlines, both split the
// same way unquoted -- while a function would also catch `command -v reader`,
// `VAR=x reader`, and every other form, and answer those wrong. Anything but
// the plain substitution is left alone to run the real command.
//
// The readers are separate programs with nothing to share, so they all start
// at once, before the package set is built, each on a process substitution
// of its own; the batch then reads each one's output in turn. Run one after
// another they were a quarter of the batch. Reading to EOF and dropping the
// trailing newlines is what `$(...)` does with the same output.
function guardPrelude(guards) {
  var start = ""
  var collect = ""

  for (var i = 0; i < GUARD_READERS.length; i++) {
    // The guards arrive already substituted, so what marks a reader as wanted
    // is the slot standing in for it, not the call it replaced.
    if (guards.indexOf(guardReaderSlot(i)) < 0) continue
    var value = "__omarchy_read_" + i
    var fd = "__omarchy_read_fd_" + i
    start += "exec {" + fd + "}< <(" + GUARD_READERS[i] + " 2>/dev/null)\n"
    // `|| :` because read reports the EOF it stops at, and a login shell may
    // have turned on errexit.
    collect += "IFS= read -r -d '' " + value + " <&$" + fd + " || :\n"
      + "exec {" + fd + "}<&-\n"
      + value + "=${" + value + "%\"${" + value + "##*[!$'\\n']}\"}\n"
  }

  return start + guardHelpers() + collect
}

function guardReaderSlot(index) {
  return "${__omarchy_read_" + index + "}"
}

function substituteGuardReaders(expression) {
  for (var i = 0; i < GUARD_READERS.length; i++)
    expression = expression.split("$(" + GUARD_READERS[i] + ")").join(guardReaderSlot(i))

  return expression
}

function guardLine(id, tag, expression) {
  return "if { " + substituteGuardReaders(expression) + "; } >/dev/null 2>&1; then echo "
    + id + ":" + tag + ":1; else echo " + id + ":" + tag + ":0; fi\n"
}

// How many subshells share the guards. Most of what is left of the batch is
// a few dozen separate programs (hardware probes, systemctl, the screen
// recorder's status), each waiting on its own process start rather than on
// a core, so running them side by side is where the time comes back. Eight
// took the shipped menu's batch from ~400ms to ~160ms on a 32-thread desktop
// (~195ms to ~55ms once the package set was cached); more stopped paying.
var GUARD_GROUPS = 8

// One bash script for every `when:`, `checked:` and `disabled:` in the menu,
// reporting `<id>:<w|c|d>:<0|1>` per line. Speed is the whole point: the menu
// opens on the last evaluation's answers, so however long this takes is how
// long a row can contradict the state it describes.
//
// Guards are dealt round-robin into GUARD_GROUPS background subshells, each
// inheriting the package set, the shadowed helpers and the readers' answers,
// and the batch exits once all of them have. Lines arrive in any order, which
// the menu never relied on: each names its row, and each is one short write
// to the pipe, which the kernel never interleaves.
//
// A group that dies part way (a guard tripping a login shell's `set -u`, say)
// has left its remaining rows unanswered, and the menu keeps the last full
// set only when the batch fails. So each group is waited for by pid, and the
// batch's status is nonzero if any of them was.
function guardScript(items) {
  var lines = []
  var ids = Object.keys(items || {})

  for (var i = 0; i < ids.length; i++) {
    var entry = items[ids[i]]
    if (!entry) continue
    if (entry.when) lines.push(guardLine(ids[i], "w", entry.when))
    if (entry.checked) lines.push(guardLine(ids[i], "c", entry.checked))
    if (entry.disabled) lines.push(guardLine(ids[i], "d", entry.disabled))
  }
  if (lines.length === 0) return ""

  var groups = []
  for (var j = 0; j < lines.length; j++) {
    var group = j % GUARD_GROUPS
    groups[group] = (groups[group] || "") + lines[j]
  }

  var script = guardPrelude(lines.join("")) + "__omarchy_groups=()\n"
  for (var k = 0; k < groups.length; k++) script += "{\n" + groups[k] + "} &\n__omarchy_groups+=($!)\n"
  return script + "__omarchy_failed=0\n"
    + 'for __omarchy_group in "${__omarchy_groups[@]}"; do wait "$__omarchy_group" || __omarchy_failed=1; done\n'
    + "((__omarchy_failed == 0))\n"
}

// An action that only asks this shell to summon one of its own plugins can be
// run in-process, skipping the bash and qs ipc spawns. Anything more than the
// bare call, such as a second command or a shell-expanded payload, is left to
// bash.
function summonAction(action) {
  var match = /^omarchy-shell shell summon ([A-Za-z0-9._-]+)(?: '([^']*)')?$/.exec(String(action || ""))
  if (!match) return null
  return { id: match[1], payload: match[2] || "{}" }
}


// Multi-select requests return stable values, without icons, in option order.
function dmenuValue(option) {
  var parts = String(option || "").split("\t")
  if (parts.length > 1) parts.shift()
  return parts.join("\t")
}

function dmenuSelections(options, selected, preserveOrder) {
  var available = options.map(dmenuValue)
  return (preserveOrder ? selected : available).filter(function(value, index, values) {
    return available.indexOf(value) !== -1 && selected.indexOf(value) !== -1 && values.indexOf(value) === index
  })
}

function toggleDmenuSelection(selected, value) {
  return selected.indexOf(value) === -1 ? selected.concat([value])
    : selected.filter(function(item) { return item !== value })
}

// Parses tab-separated records from `omarchy-menu-keybindings --records`:
// "<display>\t<dispatcher>\t<arg>". Keeps any literal tabs inside <arg>.
function parseKeybindingsRecords(raw) {
  var lines = String(raw || "").split("\n")
  var entries = []
  var options = []
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    if (!line) continue
    var firstTab = line.indexOf("\t")
    if (firstTab < 0) {
      entries.push({ label: line, dispatcher: "", arg: "" })
      options.push(line)
      continue
    }
    var label = line.slice(0, firstTab)
    var rest = line.slice(firstTab + 1)
    var secondTab = rest.indexOf("\t")
    var dispatcher = secondTab < 0 ? rest : rest.slice(0, secondTab)
    var arg = secondTab < 0 ? "" : rest.slice(secondTab + 1)
    entries.push({ label: label, dispatcher: dispatcher, arg: arg })
    options.push(label)
  }
  return { entries: entries, options: options }
}

// Returns a copy of items with label/title/description replaced from a
// translation catalog ({id: {label, title, description}}), as shipped in
// default/i18n/<code>/menu.json. The English label stays searchable by
// moving it into searchTerms when the translation differs — searchTerms
// feed search but never resolveRoute, so English words do not become
// routable commands in other languages. Items without a
// catalog entry pass through untouched, so an incomplete (or missing)
// catalog degrades to English row by row. Applied to the default items
// before the user extension merges, so user rows and retitles always win.
function applyTranslations(items, catalog) {
  var source = Array.isArray(items) ? items : []
  var strings = (catalog && typeof catalog === "object") ? catalog : ({})
  var out = []
  for (var i = 0; i < source.length; i++) {
    var entry = source[i]
    var translated = entry && strings[entry.id]
    if (!translated || typeof translated !== "object") {
      out.push(entry)
      continue
    }
    var next = {}
    for (var k in entry) next[k] = entry[k]
    if (translated.label) {
      if (translated.label !== entry.label && entry.label) {
        var terms = Array.isArray(entry.searchTerms) ? entry.searchTerms.slice() : []
        if (terms.indexOf(entry.label) < 0) terms.push(entry.label)
        next.searchTerms = terms
      }
      next.label = translated.label
    }
    if (translated.title) next.title = translated.title
    if (translated.description) next.description = translated.description
    out.push(next)
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    summonAction: summonAction,
    guardReaders: GUARD_READERS,
    guardScript: guardScript,
    stripJsonc: stripJsonc,
    normalizeAliases: normalizeAliases,
    normalizeItem: normalizeItem,
    parseMenuJsonc: parseMenuJsonc,
    keepMenuRows: keepMenuRows,
    mergeMenuSources: mergeMenuSources,
    mergeAppRows: mergeAppRows,
    swapProviderRows: swapProviderRows,
    item: item,
    resolveRoute: resolveRoute,
    slugify: slugify,
    depthFor: depthFor,
    pathFor: pathFor,
    parentPathFor: parentPathFor,
    isDescendantOf: isDescendantOf,
    childCount: childCount,
    isVisible: isVisible,
    altVariant: altVariant,
    altVariantIds: altVariantIds,
    isDisabled: isDisabled,
    labelFor: labelFor,
    searchableToken: searchableToken,
    leafIdFor: leafIdFor,
    snapshotTitleParts: snapshotTitleParts,
    nameSearchText: nameSearchText,
    termInSearchWords: termInSearchWords,
    descriptionTextMatches: descriptionTextMatches,
    fuzzyScore: fuzzyScore,
    matchesQuery: matchesQuery,
    searchScore: searchScore,
    parseFrecency: parseFrecency,
    frecencyScore: frecencyScore,
    recordFrecency: recordFrecency,
    pruneFrecency: pruneFrecency,
    topFrecencyIds: topFrecencyIds,
    buildShortcutMap: buildShortcutMap,
    shortcutForEntry: shortcutForEntry,
    evaluateMath: evaluateMath,
    evaluateUnitConversion: evaluateUnitConversion,
    evaluateQuickTools: evaluateQuickTools,
    webFallbackRows: webFallbackRows,
    dmenuValue: dmenuValue,
    dmenuSelections: dmenuSelections,
    toggleDmenuSelection: toggleDmenuSelection,
    parseKeybindingsRecords: parseKeybindingsRecords,
    displayRow: displayRow,
    applyTranslations: applyTranslations
  }
}
