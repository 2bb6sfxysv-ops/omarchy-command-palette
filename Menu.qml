import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "MenuModel.js" as MenuModel

Item {
  id: root

  // Injected by omarchy-shell when this plugin is summoned.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  // Plugin lifecycle hooks. The host calls open(payloadJson) after
  // `omarchy-shell shell summon omarchy.menu ...` and close() when hidden.
  property string pendingInitialMenu: "root"

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }

    if (payload.fontFamily) root.fontFamily = payload.fontFamily
    if (root.defaultMenuItems.length === 0) defaultMenuFile.reload()

    if (payload.mode === "keybindings") {
      root.openKeybindings()
    } else if (payload.mode === "select" || payload.mode === "input") {
      root.openDmenu(payload)
    } else {
      root.openRoute(payload.initialMenu || payload.menu || "root")
    }
  }

  function close() {
    root.cancel()
  }

  function refresh() {
    defaultMenuFile.reload()
    userMenuFile.reload()
    languageFile.reload()
    menuCatalogFile.reload()
    root.refreshKeybindings()
    return "ok"
  }

  function ping() { return "ok" }

  property string fontFamily: Style.font.menuFamily
  property string defaultMenuPath: omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
  property string userMenuPath: Quickshell.env("HOME") + "/.config/omarchy/extensions/omarchy-menu.jsonc"
  property string language: "en"
  property var menuCatalog: ({})
  readonly property string languagePath: Quickshell.env("OMARCHY_LANGUAGE_FILE") || ((Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/language")
  readonly property string frecencyPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/menu-frecency.json"

  property var defaultMenuItems: []
  property var userMenuItems: []
  property bool defaultMenuSettled: false
  property bool userMenuSettled: false
  property bool opened: false
  property string mode: "menu"
  readonly property bool dmenuActive: mode === "select" || mode === "input" || mode === "keybindings"
  property string dmenuPrompt: ""
  property var dmenuOptions: []
  property string keybindingsRaw: ""
  property var keybindingsEntries: []
  property var keybindingsOptions: []
  property var shortcutMap: ({ byRoute: ({}), byPanel: ({}), byCmd: ({}) })
  property bool keybindingsLoaded: false
  property bool keybindingsRefreshPending: false
  property var displayRows: []
  property bool dmenuMultiple: false
  property var dmenuSelected: []
  property var dmenuSaved: []
  property string dmenuChangeKey: ""
  property var dmenuOnChange: []
  property string selectionFile: ""
  property string doneFile: ""
  property int dmenuWidth: 300
  property int dmenuMaxHeight: 0
  property bool requestActive: false
  property bool rowsLoaded: false
  property string activeMenu: "root"
  property string filterText: ""
  onFilterTextChanged: if (filterInput.text !== filterText) filterInput.text = filterText
  property int selectedIndex: 0
  property bool cursorActive: false
  property bool altHeld: false
  property bool ctrlHeld: false
  property string toolModeBadge: ""
  property int requestSerial: 0
  property int applySerial: 0
  property var items: ({})
  property var itemOrder: []
  property var navStack: []
  property var providersLoaded: ({})
  property var providerQueue: []
  property int providerRevision: 0
  property var frecencyStore: ({})

  readonly property var paletteTabOrder: ["root", "apps", "appearance", "trigger", "setup", "install", "remove", "update", "learn", "system"]
  property var paletteTabs: [{ id: "root", label: "All", icon: "󰍉" }]
  readonly property bool showTabsRow: !root.dmenuActive && root.navStack.length === 0 && root.isTopLevelTab(root.activeMenu)
  readonly property bool showBreadcrumbRow: !root.dmenuActive && !root.showTabsRow && root.activeMenu !== "root"
  property var breadcrumbs: []

  // Shared application engine (entries, hidden filters, icons, launch, removal).
  readonly property var appLibrary: root.shell ? root.shell.appLibrary : null
  property bool deleteConfirmOpen: false
  property var deleteTarget: null
  onOpenedChanged: if (!opened) { deleteConfirmOpen = false; deleteTarget = null; altHeld = false; ctrlHeld = false }

  // Live Omarchy theme palette tokens.
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color accent: Commons.Color.accent
  property color muted: Commons.Color.muted
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  property color selectedBorder: Commons.Color.menu.selectedBorder
  property var selectedBorderSpec: Border.surfaceSpec("menu", "selected-border", selectedBorder, 0)
  readonly property real rowReservedBorderLeft: Border.left(selectedBorderSpec)
  readonly property real rowReservedBorderRight: Border.right(selectedBorderSpec)
  readonly property int cornerRadius: Style.cornerRadius

  // Compact command palette geometry.
  property int contentMargin: Style.space(12)
  property int headerHeight: Math.max(Style.space(42), Style.font.title + Style.space(18))
  property int stripHeight: Style.space(30)
  property int footerHeight: Style.space(30)
  property int contentSpacing: Style.space(8)
  property int baseRowHeight: Math.max(Style.space(38), Style.font.body + Style.space(18))
  property int detailRowHeight: Math.max(Style.space(48), Style.font.body + Style.font.bodySmall + Style.space(18))
  property int sectionHeight: Style.space(24)
  property int rowPeek: Math.round(baseRowHeight * 0.55)
  property int rowSpacing: Math.max(2, Style.space(2))
  property int layoutSerial: 0
  property bool searchDivider: false

  readonly property int maxPaletteSearchResults: 60
  readonly property bool showingStrip: root.showTabsRow || root.showBreadcrumbRow
  readonly property bool showingFooter: root.mode !== "input"
  readonly property real borderVert: Border.top(borderSpec) + Border.bottom(borderSpec)
  readonly property int stripTotal: root.showingStrip ? (root.contentSpacing + root.stripHeight) : 0
  readonly property int dividerGap: root.mode === "input" ? 0 : (1 + root.contentSpacing * 2)
  readonly property int footerTotal: root.showingFooter ? (1 + root.contentSpacing * 2 + root.footerHeight) : 0
  readonly property int chromeHeight: Math.ceil(root.borderVert) + root.contentMargin * 2
    + root.headerHeight
    + root.stripTotal
    + root.dividerGap
    + root.footerTotal

  property int cardWidth: Math.min(
    root.dmenuActive ? Style.space(root.dmenuWidth) : Style.space(720),
    panel.width - Style.gapsOut * 2
  )
  property int visibleRowsHeight: root.dmenuActive
    ? dmenuRowListHeight(layoutSerial, filterText)
    : rowListHeight(layoutSerial, filterText, searchDivider)
  property int cardHeight: root.dmenuActive
    ? Math.min(root.chromeHeight + (root.mode === "input" ? 0 : visibleRowsHeight), panel.height - Style.gapsOut * 2)
    : Math.min(root.chromeHeight + visibleRowsHeight, panel.height - Style.gapsOut * 2)

  function isTopLevelTab(id) {
    return root.paletteTabOrder.indexOf(id) >= 0
  }

  function computePaletteTabs() {
    var tabs = [{ id: "root", label: "All", icon: "󰍉" }]
    for (var i = 1; i < root.paletteTabOrder.length; i++) {
      var id = root.paletteTabOrder[i]
      var entry = root.item(id)
      if (!entry || !root.isVisible(entry)) continue
      tabs.push({ id: id, label: entry.label, icon: entry.icon || "" })
    }
    return tabs
  }

  function computeBreadcrumbs() {
    var chain = []
    var cur = root.item(root.activeMenu)
    var guard = 0
    while (cur && cur.id !== "root" && guard < 16) {
      chain.unshift({ id: cur.id, label: cur.label })
      cur = cur.parent ? root.item(cur.parent) : null
      guard += 1
    }
    chain.unshift({ id: "root", label: "All" })
    return chain
  }

  function sectionLabel(sectionName) {
    if (sectionName === "tools") return "QUICK TOOL"
    if (sectionName === "frequent") return "RECENT"
    if (sectionName === "categories") return "BROWSE"
    if (sectionName === "matches") return "MATCHES"
    if (sectionName === "drilldown") return "MORE MATCHES"
    if (sectionName === "web") return "WEB"
    return ""
  }

  function sectionHeaderHeight(sectionName) {
    return root.sectionLabel(sectionName) ? root.sectionHeight : 0
  }

  function recordUsage(id) {
    if (!id || id.indexOf("tool.") === 0 || id.indexOf("dmenu.") === 0 || id === "root") return
    root.frecencyStore = MenuModel.recordFrecency(root.frecencyStore, id, Date.now())
    frecencyFile.setText(JSON.stringify(root.frecencyStore))
  }

  function finishRequest(selection) {
    if (!root.requestActive || !root.doneFile) {
      root.opened = false
      return
    }

    var activeSelectionFile = root.selectionFile
    var activeDoneFile = root.doneFile
    root.requestActive = false
    root.selectionFile = ""
    root.doneFile = ""

    if (selection === null || selection === undefined) {
      resultProc.command = ["bash", "-c", ": > " + Util.shellQuote(activeDoneFile)]
    } else {
      resultProc.command = ["bash", "-c", "printf '%s\\n' " + Util.shellQuote(selection) + " > " + Util.shellQuote(activeSelectionFile) + "; : > " + Util.shellQuote(activeDoneFile)]
    }
    resultProc.running = true
  }

  function runAction(action) {
    var command = String(action || "")
    if (!command) return

    var summon = MenuModel.summonAction(command)
    if (summon) {
      if (summon.id === "omarchy.menu") {
        root.open(summon.payload)
        return
      }
      if (root.shell && root.shell.summon(summon.id, summon.payload)) return
    }

    Util.execDetached(command)
  }

  function runTool(toolKind, payload) {
    if (toolKind === "copy") {
      Util.execArgv(["wl-copy", "--", String(payload || "")])
      var preview = String(payload || "")
      if (preview.length > 48) preview = preview.slice(0, 48) + "…"
      Util.execArgv(["omarchy-notification-send", "-g", "󰅌", "Copied", preview])
    } else if (toolKind === "url") {
      Util.execArgv(["xdg-open", String(payload || "")])
    } else if (toolKind === "shell-term") {
      Util.execArgv([
        "xdg-terminal-exec", "-e", "bash", "-c",
        "bash -lc \"$1\"; printf '\\n\\033[2mPress any key to close...\\033[0m'; read -n 1 -s -r",
        "_",
        String(payload || "")
      ])
    } else if (toolKind === "shell-bg") {
      Util.execDetached(String(payload || ""))
    }
  }

  function isSnapshotRow(itemId) {
    var entry = root.item(itemId)
    return !!(entry && entry.snapshotTitle)
  }

  function showsTwoLines(kind, itemId, detail) {
    if (!detail) return false
    if (kind === "tool" || kind === "app" || kind === "dmenu") return true
    if (root.isSnapshotRow(itemId)) return true
    return false
  }

  function rowHeightForRow(row) {
    if (!row) return root.baseRowHeight
    return root.showsTwoLines(row.kind, row.itemId, row.detail) ? root.detailRowHeight : root.baseRowHeight
  }

  function availableRowsHeight() {
    var top = root.dmenuActive
      ? (panel.cardTop >= 0 ? panel.cardTop : Style.gapsOut)
      : panel.paletteTop
    var available = panel.height - top - Style.gapsOut - root.chromeHeight
    if (root.dmenuActive && panel.maxRowsHeight >= 0) available = Math.min(available, panel.maxRowsHeight)
    var cap = root.dmenuActive ? Math.round(panel.height * 0.7) : Math.round(panel.height * 0.62)
    return Math.max(root.baseRowHeight, Math.min(available, cap))
  }

  function foldedListHeight(totals, available) {
    var count = totals.length
    if (count === 0) return root.baseRowHeight
    if (totals[count - 1] <= available) return totals[count - 1]

    var peek = root.rowPeek
    var full = 0
    while (full < count && totals[full] <= available) full++
    while (full > 1 && totals[full - 1] + root.rowSpacing + peek > available) full--
    if (full < 1) return Math.max(available, root.baseRowHeight)

    return totals[full - 1] + root.rowSpacing + peek
  }

  function rowListHeight(_serial, _filter, _divider) {
    var rows = root.displayRows
    if (rows.length === 0) return Math.max(root.baseRowHeight * 2, Style.space(96))

    var totals = []
    var total = 0
    var previousSection = null

    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (i > 0) total += root.rowSpacing
      if (row.section !== previousSection) total += root.sectionHeaderHeight(row.section)
      total += root.rowHeightForRow(row)
      previousSection = row.section
      totals.push(total)
    }

    return foldedListHeight(totals, availableRowsHeight())
  }

  function dmenuRowListHeight(_serial, _filter) {
    if (root.mode === "input") return 0
    var rows = root.displayRows
    if (rows.length === 0) return root.baseRowHeight

    var available = availableRowsHeight()
    if (root.dmenuMaxHeight > 0) available = Math.min(available, Style.space(root.dmenuMaxHeight))

    var totals = []
    var total = 0
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) total += root.rowSpacing
      total += root.rowHeightForRow(rows[i])
      totals.push(total)
    }

    return foldedListHeight(totals, available)
  }

  function item(id) {
    return root.items[id] || null
  }

  function stripJsonc(raw) { return MenuModel.stripJsonc(raw) }
  function normalizeAliases(value) { return MenuModel.normalizeAliases(value) }
  function normalizeItem(id, raw) { return MenuModel.normalizeItem(id, raw) }
  function parseMenuJsonc(raw) { return MenuModel.parseMenuJsonc(raw) }

  function parseCatalog(raw) {
    try {
      var parsed = JSON.parse(raw || "{}")
      return (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  function setLanguage(raw) {
    var code = String(raw || "").trim()
    if (!/^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(code)) code = "en"
    if (root.language === code) return
    root.language = code
    menuCatalogFile.reload()
    keybindingsPreloadTimer.stop()
    keybindingsRefreshTimer.restart()
  }

  function rebuildItemsFromSources(skipGuards) {
    var translatedDefaults = MenuModel.applyTranslations(root.defaultMenuItems, root.menuCatalog)
    var rootCatalog = root.menuCatalog.root
    var mergedMenu = MenuModel.mergeMenuSources(translatedDefaults, root.userMenuItems, rootCatalog && rootCatalog.label)
    root.providerRevision += 1
    root.providersLoaded = ({})
    root.providerQueue = []
    root.items = mergedMenu.items
    root.itemOrder = mergedMenu.itemOrder
    root.rowsLoaded = true
    root.paletteTabs = root.computePaletteTabs()
    root.breadcrumbs = root.computeBreadcrumbs()
    if (!skipGuards && root.defaultMenuSettled && root.userMenuSettled) root.evaluateGuards()
    if (root.opened) {
      root.loadProviderForMenu("apps")
      root.rebuildDisplay()
      if (!root.dmenuActive) {
        if (root.filterText.trim()) root.loadProvidersForSearch()
        else root.loadProviderForMenu(root.activeMenu)
      }
    }
  }

  readonly property var providers: ({
    "fonts": {
      script: "current=$(omarchy-font-current 2>/dev/null); omarchy-font-list 2>/dev/null | while read -r f; do [[ -z $f ]] && continue; printf '%s\\t%s\\t%s\\n' \"$f\" \"$f\" \"$current\"; done",
      icon: "",
      volatile: true,
      actionFor: function(value) { return "omarchy-font-set " + Util.shellQuote(value) }
    },
    "power-profiles": {
      script: "current=$(powerprofilesctl get 2>/dev/null); omarchy-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
      icon: "\udb81\udc0b",
      labelFor: function(value) {
        if (value === "power-saver") return Commons.I18n.t("menu.powerProfilePowerSaver")
        if (value === "balanced") return Commons.I18n.t("menu.powerProfileBalanced")
        if (value === "performance") return Commons.I18n.t("menu.powerProfilePerformance")
        return value
      },
      actionFor: function(value) { return "omarchy-powerprofiles-set autodetect " + Util.shellQuote(value) }
    },
    "kernels": {
      script: "current=$(omarchy-kernel get 2>/dev/null); omarchy-kernel list 2>/dev/null | while read -r k; do [[ -z $k ]] && continue; printf '%s\\t%s\\t%s\\n' \"$k\" \"$k\" \"$current\"; done",
      icon: "\uf17c",
      volatile: true,
      actionFor: function(value) { return "omarchy-kernel set " + Util.shellQuote(value) }
    },
    "snapshots": {
      script: "[[ $(omarchy-boot-backend) == systemd-boot ]] || exit 0; omarchy-snapshot list 2>/dev/null | while IFS=$'\\t' read -r n title; do [[ -z $n ]] && continue; printf '%s\\t%s\\t\\n' \"$title\" \"$n\"; done",
      icon: "\udb80\udc6f",
      volatile: true,
      actionFor: function(value) { return "omarchy-launch-floating-terminal-with-presentation omarchy-snapshot boot " + Util.shellQuote(value) }
    },
    "languages": {
      script: "current=$(omarchy-language 2>/dev/null); omarchy-language list 2>/dev/null | while IFS=$'\\t' read -r name code english; do [[ -z $code ]] && continue; printf '%s\\t%s\\t%s\\t%s\\n' \"$name\" \"$code\" \"$current\" \"$english\"; done",
      icon: "\uf1ab",
      volatile: true,
      actionFor: function(value) { return "omarchy-language " + Util.shellQuote(value) }
    }
  })

  function slugify(value) { return MenuModel.slugify(value) }

  function mergeAppRows() {
    if (!root.appLibrary) return

    var rows = root.appLibrary.sortedEntries("")
    var appRows = []
    for (var j = 0; j < rows.length; j++) {
      var entry = rows[j].entry
      var appId = String(entry.id || "")
      if (!appId) continue
      var subtext = root.appLibrary.entrySubtext(entry)
      var aliases = subtext ? [subtext] : []
      try {
        if (entry.keywords && typeof entry.keywords.join === "function") aliases = aliases.concat(entry.keywords)
      } catch (e) { }
      appRows.push({
        id: "apps." + appId,
        parent: "apps",
        kind: "app",
        icon: "",
        appIcon: String(entry.icon || ""),
        appId: appId,
        label: root.appLibrary.entryName(entry),
        title: "",
        target: "",
        description: subtext,
        action: "",
        provider: "",
        aliases: aliases,
        searchTerms: [],
        when: "",
        checked: "",
        disabled: "",
        order: 0
      })
    }

    var merged = MenuModel.mergeAppRows(root.items, root.itemOrder, appRows)
    root.items = merged.items
    root.itemOrder = merged.itemOrder
    if (root.opened) root.rebuildDisplay()
  }

  readonly property int providerTimeoutMs: 8000
  readonly property int guardTimeoutMs: 10000
  readonly property int keybindingsTimeoutMs: 5000
  readonly property int runnerMaxOutputBytes: 512 * 1024

  function utf8ByteLength(value) {
    var s = String(value || "")
    var n = 0
    for (var i = 0; i < s.length; i++) {
      var code = s.charCodeAt(i)
      if (code < 0x80) n += 1
      else if (code < 0x800) n += 2
      else if (code >= 0xd800 && code <= 0xdbff && i + 1 < s.length) {
        n += 4
        i += 1
      } else n += 3
    }
    return n
  }

  function boundedBashCommand(timeoutSeconds, script) {
    var cap = root.runnerMaxOutputBytes + 2
    return [
      "timeout", "--kill-after=1s", timeoutSeconds + "s",
      "bash", "-c",
      "set -o pipefail; bash -lc \"$1\" | head -c " + cap,
      "_",
      String(script || "")
    ]
  }

  function boundedExecCommand(timeoutSeconds, argv) {
    var cap = root.runnerMaxOutputBytes + 2
    return [
      "timeout", "--kill-after=1s", timeoutSeconds + "s",
      "bash", "-c",
      "set -o pipefail; \"$@\" | head -c " + cap,
      "_"
    ].concat(argv)
  }

  function startProviderForMenu(id) {
    var entry = root.item(id)
    if (!entry || !entry.provider || root.providersLoaded[id]) return
    if (entry.provider === "apps") {
      root.providersLoaded[id] = true
      root.mergeAppRows()
      return
    }
    var spec = root.providers[entry.provider]
    if (!spec) return

    root.providersLoaded[id] = true
    providerProc.menuId = id
    providerProc.providerKey = entry.provider
    providerProc.revision = root.providerRevision
    providerProc.collected = ""
    providerProc.outputBytes = 0
    providerProc.overflowed = false
    providerProc.aborted = false
    providerProc.activeRun = true
    providerProc.command = root.boundedBashCommand(Math.ceil(root.providerTimeoutMs / 1000), spec.script)
    providerTimer.restart()
    providerProc.running = true
  }

  function mergeProviderRows(rows, menuId, providerKey) {
    var spec = root.providers[providerKey]
    if (!spec) return
    var lines = String(rows || "").split("\n")
    var providerRows = []
    var takenIds = ({})
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var parts = line.split("\t")
      var rawLabel = parts[0] || ""
      var titleParts = providerKey === "snapshots" ? MenuModel.snapshotTitleParts(rawLabel) : [rawLabel, ""]
      var label = spec.labelFor ? spec.labelFor(titleParts[0]) : titleParts[0]
      var value = parts[1] || parts[0] || ""
      var current = parts[2] || ""
      if (!label) continue
      var rowId = menuId + "." + root.slugify(value)
      while (takenIds[rowId]) rowId += "-"
      takenIds[rowId] = true

      providerRows.push({
        id: rowId,
        parent: menuId,
        kind: "action",
        icon: (value === current) ? "✓" : (spec.icon || ""),
        label: label,
        title: "",
        target: "",
        description: titleParts[1],
        snapshotTitle: providerKey === "snapshots" ? rawLabel : "",
        action: spec.actionFor(value),
        provider: "",
        aliases: [],
        searchTerms: (parts[3] ? [parts[3]] : []).concat(label !== rawLabel ? [rawLabel] : []),
        when: "",
        checked: "",
        disabled: "",
        order: 0
      })
    }
    var merged = MenuModel.swapProviderRows(root.items, root.itemOrder, menuId, providerRows)
    root.items = merged.items
    root.itemOrder = merged.itemOrder
    if (root.opened) root.rebuildDisplay()
  }

  function startNextProvider() {
    if (providerProc.running) return
    while (root.providerQueue.length > 0) {
      var id = root.providerQueue.shift()
      var entry = root.item(id)
      if (!entry || !entry.provider || root.providersLoaded[id]) continue
      root.startProviderForMenu(id)
      return
    }
  }

  function invalidateVolatileProvider(id) {
    var entry = root.item(id)
    var spec = entry && entry.provider ? root.providers[entry.provider] : null
    if (spec && spec.volatile) root.providersLoaded[id] = false
  }

  function loadProviderForMenu(id) {
    var entry = root.item(id)
    if (!entry || !entry.provider || root.providersLoaded[id]) return
    if (entry.provider === "apps") {
      root.startProviderForMenu(id)
      return
    }
    if (providerProc.running) {
      if (root.providerQueue.indexOf(id) < 0) root.providerQueue = root.providerQueue.concat([id])
      return
    }
    root.startProviderForMenu(id)
  }

  function loadProvidersForSearch() {
    var active = root.item(root.activeMenu) ? root.activeMenu : "root"
    for (var i = 0; i < root.itemOrder.length; i++) {
      var entry = root.item(root.itemOrder[i])
      if (!entry || !entry.provider || root.providersLoaded[entry.id]) continue
      if (active !== "root" && entry.id !== active && !root.isDescendantOf(entry.id, active)) continue
      if (!root.isVisible(entry)) continue
      root.loadProviderForMenu(entry.id)
    }
  }

  function depthFor(id) { return MenuModel.depthFor(root.items, id) }
  function pathFor(id) { return MenuModel.pathFor(root.items, id) }
  function parentPathFor(id) { return MenuModel.parentPathFor(root.items, id) }
  function isDescendantOf(id, ancestorId) { return MenuModel.isDescendantOf(root.items, id, ancestorId) }
  function childCount(id) { return MenuModel.childCount(root.items, root.itemOrder, id) }
  function isVisible(entry) { return MenuModel.isVisible(root.items, root.itemOrder, root.whenResults, entry) }
  function labelFor(entry) { return MenuModel.labelFor(entry, root.checkedResults, root.disabledResults) }
  function isDisabled(entry) { return MenuModel.isDisabled(root.disabledResults, entry) }

  function matchesQuery(entry, query) {
    return MenuModel.matchesQuery(entry, query, root.isVisible(entry) && !root.isDisabled(entry))
  }

  function searchScore(entry, query, nowMs) {
    var freq = MenuModel.frecencyScore(root.frecencyStore, entry.id, nowMs)
    return MenuModel.searchScore(root.items, entry, query, freq)
  }

  function displayRow(entry, detail, score, section) {
    var shortcut = MenuModel.shortcutForEntry(root.shortcutMap, entry)
    return MenuModel.displayRow(root.items, root.itemOrder, root.checkedResults, root.disabledResults, entry, detail, score, section, shortcut)
  }

  function rowSelectable(index) {
    if (index < 0 || index >= displayModel.count) return false
    return !displayModel.get(index).disabled
  }

  function nextSelectable(from, direction) {
    var count = displayModel.count
    if (count === 0) return -1
    var step = direction < 0 ? -1 : 1
    var index = ((from % count) + count) % count
    for (var i = 0; i < count; i++) {
      if (root.rowSelectable(index)) return index
      index = (index + step + count) % count
    }
    return -1
  }

  function settleCursor() {
    var target = root.nextSelectable(root.selectedIndex, 1)
    root.selectedIndex = target >= 0 ? target : 0
    root.cursorActive = target >= 0
  }

  function rebuildDmenuDisplay() {
    displayModel.clear()
    root.searchDivider = false
    root.toolModeBadge = ""

    if (root.mode === "input") {
      root.displayRows = []
      layoutSerial += 1
      return
    }

    var rows = []
    if (root.dmenuMultiple && root.dmenuOnChange.length === 0) {
      rows.push({
        itemId: "dmenu.apply", disabled: false, kind: "dmenu", icon: "", iconFont: "",
        appIcon: "", appId: "", label: Commons.I18n.t("common.apply"), target: "",
        detail: Commons.I18n.tn("menu.selectedCount", root.dmenuSelected.length).arg(Commons.I18n.formatNumber(root.dmenuSelected.length)),
        path: "", childCount: 0, action: "", provider: "", score: -1, section: "",
        shortcut: "", toolKind: ""
      })
    }
    var query = root.filterText.trim().toLowerCase()
    for (var i = 0; i < root.dmenuOptions.length; i++) {
      var parts = String(root.dmenuOptions[i] || "").split("\t")
      var icon = parts.length > 1 ? parts.shift() : ""
      var label = parts.shift() || ""
      var detail = parts.join("\t")
      if (query && label.toLowerCase().indexOf(query) < 0
          && detail.toLowerCase().indexOf(query) < 0
          && MenuModel.fuzzyScore(query.replace(/\s+/g, ""), (label + " " + detail).toLowerCase()) < 0) continue
      rows.push({
        itemId: "dmenu." + i,
        disabled: false,
        kind: "dmenu",
        icon: root.dmenuMultiple ? (root.dmenuSelected.indexOf(MenuModel.dmenuValue(root.dmenuOptions[i])) !== -1 ? "✓" : "○") : icon,
        iconFont: "",
        appIcon: "",
        appId: "",
        label: label,
        target: "",
        detail: detail,
        path: "",
        childCount: 0,
        action: "",
        provider: "",
        score: i,
        section: "",
        shortcut: "",
        toolKind: ""
      })
    }

    root.displayRows = rows
    if (rows.length > 0) displayModel.append(rows)
    layoutSerial += 1

    if (displayModel.count === 0) selectedIndex = 0
    else if (selectedIndex >= displayModel.count) selectedIndex = displayModel.count - 1
    else if (selectedIndex < 0) selectedIndex = 0

    Qt.callLater(function() {
      if (displayModel.count > 0) root.revealCursor()
    })
  }

  function updateDmenuChecks() {
    for (var i = 0; i < displayModel.count; i++) {
      var row = displayModel.get(i)
      if (row.itemId === "dmenu.apply") {
        displayModel.setProperty(i, "detail", Commons.I18n.tn("menu.selectedCount", root.dmenuSelected.length).arg(Commons.I18n.formatNumber(root.dmenuSelected.length)))
      } else if (row.kind === "dmenu") {
        var value = MenuModel.dmenuValue(root.dmenuOptions[Number(row.itemId.substring(6))])
        displayModel.setProperty(i, "icon", root.dmenuSelected.indexOf(value) !== -1 ? "✓" : "○")
      }
    }
  }

  function rebuildDisplay() {
    if (root.dmenuActive) {
      root.rebuildDmenuDisplay()
      return
    }

    displayModel.clear()
    root.breadcrumbs = root.computeBreadcrumbs()

    if (!root.rowsLoaded) return

    var active = root.item(root.activeMenu) ? root.activeMenu : "root"
    root.activeMenu = active
    var rows = []
    var rawQuery = root.filterText
    var query = rawQuery.trim()
    var nowMs = Date.now()
    root.searchDivider = false
    root.toolModeBadge = ""

    if (query) {
      var tools = MenuModel.evaluateQuickTools(rawQuery)
      root.toolModeBadge = tools.modeBadge
      var explicitMode = tools.modeBadge === "SHELL" || tools.modeBadge === "WEB"

      if (explicitMode) {
        rows = tools.rows
      } else {
        var currentRows = []
        var drilldownRows = []

        for (var i = 0; i < root.itemOrder.length; i++) {
          var entry = root.item(root.itemOrder[i])
          if (!entry || entry.id === "root") continue
          if (!root.isDescendantOf(entry.id, active)) continue
          if (!root.matchesQuery(entry, query)) continue

          var detail = ""
          if (entry.kind === "app") detail = entry.description || ""
          else if (root.isSnapshotRow(entry.id) && entry.description) detail = entry.description
          else detail = root.parentPathFor(entry.id)

          var row = root.displayRow(entry, detail, root.searchScore(entry, query, nowMs))
          if (active === "root" || entry.parent === active) currentRows.push(row)
          else drilldownRows.push(row)
        }

        var searchSort = function(a, b) {
          if (a.score !== b.score) return a.score - b.score
          return a.path.localeCompare(b.path)
        }

        currentRows.sort(searchSort)
        drilldownRows.sort(searchSort)

        if (active === "root") {
          currentRows = currentRows.slice(0, root.maxPaletteSearchResults)
          for (var m = 0; m < currentRows.length; m++) currentRows[m].section = tools.rows.length > 0 ? "matches" : ""
          rows = tools.rows.concat(currentRows)
        } else {
          root.searchDivider = currentRows.length > 0 && drilldownRows.length > 0
          if (root.searchDivider) {
            for (var d = 0; d < drilldownRows.length; d++) drilldownRows[d].section = "drilldown"
          }
          if (tools.rows.length > 0) {
            for (var c = 0; c < currentRows.length; c++) currentRows[c].section = "matches"
          }
          rows = tools.rows.concat(currentRows, drilldownRows)
        }

        if (rows.length === 0) {
          var webRows = MenuModel.webFallbackRows(rawQuery)
          for (var w = 0; w < webRows.length; w++) webRows[w].section = "web"
          rows = webRows
        }
      }
    } else {
      var altVariants = MenuModel.altVariantIds(root.items, root.itemOrder)

      // On the unified All view, surface frequently/recently used items first.
      var usedIds = ({})
      if (active === "root") {
        var topIds = MenuModel.topFrecencyIds(root.frecencyStore, 15, nowMs)
        var recentRows = []
        for (var r = 0; r < topIds.length && recentRows.length < 5; r++) {
          var recEntry = root.item(topIds[r])
          if (!recEntry || recEntry.id === "root") continue
          if (root.isTopLevelTab(recEntry.id)) continue
          if (altVariants[recEntry.id]) continue
          if (!root.isVisible(recEntry) || root.isDisabled(recEntry)) continue
          var recDetail = recEntry.kind === "app" ? (recEntry.description || "") : root.parentPathFor(recEntry.id)
          recentRows.push(root.displayRow(recEntry, recDetail, recentRows.length, "frequent"))
          usedIds[recEntry.id] = true
        }
        rows = rows.concat(recentRows)
      }

      var browseRows = []
      for (var j = 0; j < root.itemOrder.length; j++) {
        var child = root.item(root.itemOrder[j])
        if (!child || child.parent !== active) continue
        if (altVariants[child.id]) continue
        if (!root.isVisible(child)) continue
        var browseSection = (active === "root" && rows.length > 0) ? "categories" : ""
        browseRows.push(root.displayRow(child, child.description, child.order, browseSection))
      }

      if (active === "apps") {
        browseRows.sort(function(a, b) {
          var aFreq = MenuModel.frecencyScore(root.frecencyStore, a.itemId, nowMs)
          var bFreq = MenuModel.frecencyScore(root.frecencyStore, b.itemId, nowMs)
          if (aFreq !== bFreq && (aFreq > 0 || bFreq > 0)) return bFreq - aFreq
          var aLabel = String(a.label || "").toLowerCase()
          var bLabel = String(b.label || "").toLowerCase()
          if (aLabel < bLabel) return -1
          if (aLabel > bLabel) return 1
          return String(a.itemId || "") < String(b.itemId || "") ? -1 : 1
        })
      }

      rows = rows.concat(browseRows)
    }

    root.displayRows = rows
    if (rows.length > 0) displayModel.append(rows)
    layoutSerial += 1

    root.settleCursor()

    Qt.callLater(function() {
      if (displayModel.count > 0) root.revealCursor()
    })
  }

  function revealCursor() {
    if (displayModel.count === 0) return
    resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)

    var item = resultList.itemAtIndex(root.selectedIndex)
    if (!item) return

    var reach = root.rowPeek + root.rowSpacing
    if (root.selectedIndex < displayModel.count - 1) {
      var maxY = Math.max(resultList.originY, resultList.originY + resultList.contentHeight - resultList.height)
      var overhang = item.y + item.height + reach - (resultList.contentY + resultList.height)
      if (overhang > 0) resultList.contentY = Math.min(resultList.contentY + overhang, maxY)
    }
    if (root.selectedIndex > 0) {
      var underhang = resultList.contentY - (item.y - reach)
      if (underhang > 0) resultList.contentY = Math.max(resultList.contentY - underhang, resultList.originY)
    }
  }

  function select(delta) {
    if (displayModel.count === 0) return
    root.disarmPointer()
    var from = cursorActive ? selectedIndex + delta : (delta < 0 ? displayModel.count - 1 : 0)
    var target = root.nextSelectable(from, delta)
    if (target < 0) return
    cursorActive = true
    selectedIndex = target
    revealCursor()
  }

  function setFilter(nextFilter) {
    panel.freezeCardTop()
    root.filterText = nextFilter
    root.selectedIndex = 0
    root.cursorActive = root.mode !== "input"
    root.disarmPointer()
    if (!root.dmenuActive && root.filterText.trim()) root.loadProvidersForSearch()
    root.rebuildDisplay()
  }

  function playNavTransition(direction) {
    if (Style.reduceMotion || !root.opened || !panel.contentRevealed) {
      navTransition.stop()
      listContainer.navOffset = 0
      listContainer.navOpacity = 1
      return
    }
    var dir = direction >= 0 ? 1 : -1
    if (Commons.I18n.rightToLeft) dir = -dir
    navTransition.stop()
    listContainer.navOffset = dir * Style.space(14)
    listContainer.navOpacity = 0.35
    navTransition.start()
  }

  function selectTab(tabId) {
    if (root.dmenuActive) return
    var tabs = root.paletteTabs
    var oldIdx = 0
    var newIdx = 0
    for (var i = 0; i < tabs.length; i++) {
      if (tabs[i].id === root.activeMenu) oldIdx = i
      if (tabs[i].id === tabId) newIdx = i
    }
    if (tabId === root.activeMenu && root.navStack.length === 0) return
    root.navStack = []
    root.activeMenu = tabId
    root.selectedIndex = 0
    root.cursorActive = true
    root.disarmPointer()
    root.rebuildDisplay()
    root.playNavTransition(newIdx >= oldIdx ? 1 : -1)
    if (root.showTabsRow) tabStrip.positionViewAtIndex(newIdx, ListView.Contain)
    root.invalidateVolatileProvider(tabId)
    root.loadProviderForMenu(tabId)
    if (tabId === "root" && root.filterText.trim()) root.loadProvidersForSearch()
    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  function cycleTab(delta) {
    if (root.dmenuActive || root.paletteTabs.length <= 1) return
    var curIdx = -1
    for (var i = 0; i < root.paletteTabs.length; i++) {
      if (root.paletteTabs[i].id === root.activeMenu) { curIdx = i; break }
    }
    var nextIdx = curIdx < 0 ? 0 : (curIdx + delta + root.paletteTabs.length) % root.paletteTabs.length
    root.selectTab(root.paletteTabs[nextIdx].id)
  }

  function setActiveMenu(id, pushHistory, fromPointer) {
    panel.freezeCardTop()
    if (!root.item(id)) id = "root"
    var changingMenu = id !== root.activeMenu
    if (pushHistory && changingMenu) root.navStack = root.navStack.concat([root.activeMenu])
    root.activeMenu = id
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = true
    if (fromPointer) pointerGate.allowInitialSample()
    else root.disarmPointer()
    root.rebuildDisplay()
    if (changingMenu) root.playNavTransition(pushHistory ? 1 : -1)
    if (fromPointer && fromPointer.x !== undefined) root.selectUnderPointer(fromPointer)
    root.invalidateVolatileProvider(id)
    root.loadProviderForMenu(id)
  }

  function goBack() {
    if (root.activeMenu === "root") return false
    if (root.navStack.length > 0) {
      var previous = root.navStack[root.navStack.length - 1]
      root.navStack = root.navStack.slice(0, root.navStack.length - 1)
      root.setActiveMenu(previous, false)
      return true
    }
    var active = root.item(root.activeMenu)
    root.setActiveMenu((active && active.parent) ? active.parent : "root", false)
    return true
  }

  function activateIndex(index, fromPointer, altOverride) {
    if (root.deleteConfirmOpen) return
    if (root.dmenuActive) {
      if (root.mode === "input") {
        root.applyDmenuSelection(root.filterText)
        return
      }
      if (index < 0 || index >= displayModel.count) return
      var picked = displayModel.get(index)
      if (root.mode === "keybindings") {
        var kbEntry = root.keybindingsEntries[Number(picked.itemId.substring(6))]
        applySerial = requestSerial
        opened = false
        if (kbEntry && kbEntry.dispatcher)
          Util.execArgv(["omarchy-menu-keybindings", "--dispatch", kbEntry.dispatcher, kbEntry.arg])
        return
      }
      if (root.dmenuMultiple) {
        if (picked.itemId === "dmenu.apply") {
          root.applyDmenuSelection(JSON.stringify(MenuModel.dmenuSelections(root.dmenuOptions, root.dmenuSelected)))
        } else {
          var value = MenuModel.dmenuValue(root.dmenuOptions[Number(picked.itemId.substring(6))])
          var selected = MenuModel.toggleDmenuSelection(selectionProc.requestedSelection(), value)
          if (root.dmenuOnChange.length > 0) {
            selectionProc.enqueue(selected)
          } else {
            root.dmenuSelected = selected
            root.updateDmenuChecks()
          }
        }
      } else {
        root.applyDmenuSelection(picked.detail ? picked.label + "\t" + picked.detail : picked.label)
      }
      return
    }

    if (!root.rowSelectable(index)) return

    var row = displayModel.get(index)
    if (row.kind === "tool") {
      var kind = row.toolKind
      if (kind === "shell-term" && (altOverride || root.altHeld)) kind = "shell-bg"
      var payload = row.action
      applySerial = requestSerial
      opened = false
      root.runTool(kind, payload)
      return
    }

    if (row.kind === "menu" || row.kind === "link") {
      var nextMenu = row.target || row.itemId
      root.recordUsage(row.itemId)
      root.setActiveMenu(nextMenu, true, fromPointer)
    } else if (row.kind === "app") {
      var appId = row.appId
      var label = row.label
      root.recordUsage(row.itemId)
      applySerial = requestSerial
      opened = false
      if (root.appLibrary) root.appLibrary.launch(appId, label)
    } else {
      var variant = (altOverride || root.altHeld) ? root.altVariantFor(row.itemId) : null
      if (variant) {
        root.recordUsage(variant.id)
        root.applySelected(variant.id, variant.action)
      } else {
        root.recordUsage(row.itemId)
        root.applySelected(row.itemId, row.action)
      }
    }
  }

  function altVariantFor(id) {
    return MenuModel.altVariant(root.items, root.whenResults, root.disabledResults, root.item(id))
  }

  function requestDeleteSelected() {
    if (!root.cursorActive || root.selectedIndex < 0 || root.selectedIndex >= displayModel.count) return
    var row = displayModel.get(root.selectedIndex)
    if (!row || row.kind !== "app") return
    root.deleteTarget = { appId: row.appId, label: row.label }
    deleteConfirm.selectedIndex = 1
    root.deleteConfirmOpen = true
  }

  function cancelDelete() {
    root.deleteConfirmOpen = false
    root.deleteTarget = null
    deleteConfirm.selectedIndex = 1
    root.disarmPointer()
    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  function confirmDelete() {
    var target = root.deleteTarget
    root.deleteConfirmOpen = false
    root.deleteTarget = null
    if (!target) return
    deleteConfirm.selectedIndex = 1
    root.disarmPointer()
    Qt.callLater(function() { filterInput.forceActiveFocus() })
    if (root.appLibrary) root.appLibrary.remove(target.appId, target.label)
  }

  function applyDmenuSelection(value) {
    applySerial = requestSerial
    opened = false
    root.finishRequest(value)
  }

  function applySelected(id, action) {
    if (!id) { cancel(); return }
    applySerial = requestSerial
    opened = false
    root.runAction(action)
  }

  function cancel() {
    if (root.dmenuActive) root.finishRequest(null)
    opened = false
    altHeld = false
    ctrlHeld = false
  }

  function openExistingMenu(initialMenu) {
    altHeld = false
    ctrlHeld = false
    requestSerial += 1
    mode = "menu"
    requestActive = false
    selectionFile = ""
    doneFile = ""
    activeMenu = root.item(initialMenu) ? initialMenu : "root"
    navStack = []
    filterText = ""
    selectedIndex = 0
    cursorActive = true
    panel.resetPresentation()
    root.disarmPointer()
    root.paletteTabs = root.computePaletteTabs()
    root.evaluateGuards()
    // Ensure apps are always indexed so instant root fuzzy search covers them.
    root.loadProviderForMenu("apps")
    opened = true
    rebuildDisplay()
    invalidateVolatileProvider(activeMenu)
    loadProviderForMenu(activeMenu)
    if (root.appLibrary) root.appLibrary.refreshIcons()

    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  function openDmenu(payload) {
    altHeld = false
    ctrlHeld = false
    requestSerial += 1
    mode = payload.mode === "input" ? "input" : "select"
    dmenuPrompt = String(payload.prompt || (mode === "input" ? Commons.I18n.t("menu.inputPrompt") : Commons.I18n.t("menu.selectPrompt")))
    dmenuOptions = Array.isArray(payload.options) ? payload.options : []
    dmenuMultiple = mode === "select" && payload.multiple === true
    dmenuOnChange = dmenuMultiple && Array.isArray(payload.onChange)
      && payload.onChange.every(function(arg) { return typeof arg === "string" }) ? payload.onChange : []
    dmenuChangeKey = String(payload.changeKey || JSON.stringify(dmenuOnChange))
    dmenuSelected = MenuModel.dmenuSelections(dmenuOptions, Array.isArray(payload.selected) ? payload.selected : [], dmenuOnChange.length > 0)
    dmenuSaved = dmenuSelected
    if (dmenuOnChange.length > 0)
      dmenuSelected = MenuModel.dmenuSelections(dmenuOptions, selectionProc.requestedSelection(), true)
    selectionFile = String(payload.selectionFile || "")
    doneFile = String(payload.doneFile || "")
    requestActive = !!doneFile
    dmenuWidth = Math.max(1, Number(payload.width || 300))
    dmenuMaxHeight = Math.max(0, Number(payload.maxHeight || 0))
    activeMenu = "root"
    navStack = []
    filterText = ""
    selectedIndex = 0
    cursorActive = mode !== "input"
    panel.resetPresentation()
    root.disarmPointer()
    opened = true
    rebuildDisplay()

    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  function keybindingsTitle() {
    var entry = root.item("learn.keybindings")
    return (entry && entry.label) ? entry.label : "Keybindings"
  }

  function refreshKeybindings() {
    if (keybindingsProc.running || keybindingsProc.activeRun) {
      root.keybindingsRefreshPending = true
      return
    }
    root.keybindingsRefreshPending = false
    keybindingsProc.collected = ""
    keybindingsProc.outputBytes = 0
    keybindingsProc.overflowed = false
    keybindingsProc.aborted = false
    keybindingsProc.activeRun = true
    keybindingsProc.command = root.boundedExecCommand(
      Math.ceil(root.keybindingsTimeoutMs / 1000),
      ["omarchy-menu-keybindings", "--records"]
    )
    keybindingsTimer.restart()
    keybindingsProc.running = true
  }

  function openKeybindings() {
    altHeld = false
    ctrlHeld = false
    requestSerial += 1
    mode = "keybindings"
    dmenuPrompt = root.keybindingsTitle()
    dmenuOptions = root.keybindingsOptions
    dmenuMultiple = false
    dmenuOnChange = []
    dmenuChangeKey = ""
    dmenuSelected = []
    dmenuSaved = []
    selectionFile = ""
    doneFile = ""
    requestActive = false
    dmenuWidth = 800
    dmenuMaxHeight = 500
    activeMenu = "root"
    navStack = []
    filterText = ""
    selectedIndex = 0
    cursorActive = true
    panel.resetPresentation()
    root.disarmPointer()
    opened = true
    rebuildDisplay()
    keybindingsPreloadTimer.stop()
    root.refreshKeybindings()

    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  ListModel { id: displayModel }

  function resolveRoute(input) {
    return MenuModel.resolveRoute(root.items, root.itemOrder, input)
  }

  function openRoute(initialMenu) {
    var id = root.resolveRoute(initialMenu)
    var entry = root.items[id]
    if (entry && entry.kind === "action" && entry.action) {
      root.cancel()
      root.runAction(entry.action)
      return "ok"
    }
    if (entry && entry.kind === "link" && entry.target) id = entry.target
    root.pendingInitialMenu = id
    root.openExistingMenu(id)
    return "ok"
  }

  function disarmPointer() {
    pointerGate.reset()
  }

  function selectUnderPointer(point) {
    resultList.forceLayout()
    var at = resultList.contentItem.mapFromItem(null, point.x, point.y)
    var index = resultList.indexAt(at.x, at.y)
    var item = resultList.itemAtIndex(index)
    if (item) root.selectFromPointer(index, item, item.mapFromItem(null, point.x, point.y))
  }

  function selectFromPointer(index, item, mouse) {
    if (!pointerGate.moved(item, mouse)) return
    if (!root.rowSelectable(index)) return
    root.cursorActive = true
    root.selectedIndex = index
  }

  Timer {
    id: providerTimer
    interval: root.providerTimeoutMs + 500
    repeat: false
    onTriggered: providerProc.abortRun()
  }

  Process {
    id: providerProc
    property string menuId: ""
    property string providerKey: ""
    property string collected: ""
    property int outputBytes: 0
    property int revision: 0
    property bool overflowed: false
    property bool aborted: false
    property bool activeRun: false

    function abortRun() {
      if (!activeRun) return
      aborted = true
      collected = ""
      providerTimer.stop()
      running = false
      Qt.callLater(function() { providerProc.finishRun(-1, -1) })
    }

    function finishRun(exitCode, exitStatus) {
      if (!activeRun) return
      activeRun = false
      providerTimer.stop()
      var ok = !aborted && !overflowed && exitCode === 0 && exitStatus === 0
      var data = ok ? collected : ""
      var runMenuId = menuId
      var runProviderKey = providerKey
      var runRevision = revision
      collected = ""
      outputBytes = 0
      if (ok && runRevision === root.providerRevision) {
        root.mergeProviderRows(data, runMenuId, runProviderKey)
        if (root.opened && root.filterText.trim()) root.loadProvidersForSearch()
      }
      Qt.callLater(function() { root.startNextProvider() })
    }

    stdout: SplitParser {
      onRead: function(data) {
        if (!providerProc.activeRun || providerProc.aborted || providerProc.overflowed) return
        providerProc.outputBytes += root.utf8ByteLength(data) + 1
        if (providerProc.outputBytes > root.runnerMaxOutputBytes) {
          providerProc.overflowed = true
          providerProc.abortRun()
          return
        }
        providerProc.collected += data + "\n"
      }
    }
    onExited: function(exitCode, exitStatus) {
      providerProc.finishRun(exitCode, exitStatus)
    }
  }

  Process {
    id: selectionProc
    property int serial: 0
    property string changeKey: ""
    property var selected: []
    property var queue: []
    property string collected: ""

    function requestedSelection() {
      for (var i = queue.length - 1; i >= 0; i--) {
        if (queue[i].key === root.dmenuChangeKey) return queue[i].selected
      }
      if (running && changeKey === root.dmenuChangeKey) return selected
      return root.dmenuSelected
    }

    function enqueue(values) {
      var selected = MenuModel.dmenuSelections(root.dmenuOptions, values, true)
      queue = queue.concat([{
        serial: root.requestSerial, key: root.dmenuChangeKey, selected: selected,
        command: root.dmenuOnChange.concat([JSON.stringify(selected)])
      }])
      if (!running) startNext()
    }

    function startNext() {
      if (queue.length === 0) return
      var change = queue[0]
      queue = queue.slice(1)
      serial = change.serial
      changeKey = change.key
      selected = change.selected
      collected = ""
      command = change.command
      running = true
    }

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: selectionProc.collected = text
    }
    onExited: function(exitCode) {
      if (changeKey === root.dmenuChangeKey && root.dmenuActive && root.dmenuOnChange.length > 0) {
        if (exitCode === 0) {
          var applied = selected
          if (collected.trim()) {
            try { applied = JSON.parse(collected) } catch (error) { applied = root.dmenuSelected }
          }
          if (Array.isArray(applied))
            root.dmenuSelected = MenuModel.dmenuSelections(root.dmenuOptions, applied, true)
          root.dmenuSaved = root.dmenuSelected
        } else {
          root.dmenuSelected = root.dmenuSaved
        }
        root.updateDmenuChecks()
      }
      startNext()
    }
  }

  Process {
    id: resultProc
    onExited: {
      if (root.applySerial === root.requestSerial)
        root.opened = false
    }
  }

  Timer {
    id: keybindingsTimer
    interval: root.keybindingsTimeoutMs + 500
    repeat: false
    onTriggered: keybindingsProc.abortRun()
  }

  Process {
    id: keybindingsProc
    property string collected: ""
    property int outputBytes: 0
    property bool overflowed: false
    property bool aborted: false
    property bool activeRun: false

    function abortRun() {
      if (!activeRun) return
      aborted = true
      collected = ""
      keybindingsTimer.stop()
      running = false
      Qt.callLater(function() { keybindingsProc.finishRun(-1, -1) })
    }

    function finishRun(exitCode, exitStatus) {
      if (!activeRun) return
      activeRun = false
      keybindingsTimer.stop()
      var ok = !aborted && !overflowed && exitCode === 0 && exitStatus === 0
      var data = ok ? collected : ""
      collected = ""
      outputBytes = 0
      if (ok && data.length > 0) {
        var firstLoad = !root.keybindingsLoaded
        if (data !== root.keybindingsRaw) {
          var parsed = MenuModel.parseKeybindingsRecords(data)
          root.keybindingsRaw = data
          root.keybindingsEntries = parsed.entries
          root.keybindingsOptions = parsed.options
          root.shortcutMap = MenuModel.buildShortcutMap(parsed.entries)
          root.keybindingsLoaded = true
          if (root.opened && root.mode === "keybindings") {
            if (firstLoad) {
              panel.cardTop = -1
              panel.maxRowsHeight = -1
            }
            root.dmenuOptions = root.keybindingsOptions
            root.rebuildDisplay()
          } else if (root.opened && !root.dmenuActive) {
            root.rebuildDisplay()
          }
        } else if (firstLoad) {
          root.keybindingsLoaded = true
        }
      }
      if (root.keybindingsRefreshPending) Qt.callLater(function() { root.refreshKeybindings() })
    }

    stdout: SplitParser {
      onRead: function(data) {
        if (!keybindingsProc.activeRun || keybindingsProc.aborted || keybindingsProc.overflowed) return
        keybindingsProc.outputBytes += root.utf8ByteLength(data) + 1
        if (keybindingsProc.outputBytes > root.runnerMaxOutputBytes) {
          keybindingsProc.overflowed = true
          keybindingsProc.abortRun()
          return
        }
        keybindingsProc.collected += data + "\n"
      }
    }
    onExited: function(exitCode, exitStatus) {
      keybindingsProc.finishRun(exitCode, exitStatus)
    }
  }

  Timer {
    id: keybindingsPreloadTimer
    interval: 800
    repeat: false
    running: true
    onTriggered: root.refreshKeybindings()
  }

  Timer {
    id: keybindingsRefreshTimer
    interval: 250
    repeat: false
    onTriggered: root.refreshKeybindings()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event || !event.name) return
      var name = String(event.name)
      if (name === "configreloaded" || name.indexOf("activelayout") !== -1)
        keybindingsRefreshTimer.restart()
    }
  }

  PointerMoveGate {
    id: pointerGate
    referenceItem: card
  }

  Connections {
    target: root.appLibrary
    function onAppsChanged() {
      if (root.providersLoaded["apps"]) root.mergeAppRows()
    }
    function onRemovalNeedsTerminal() {
      if (root.opened) root.cancel()
    }
  }

  FileView {
    id: frecencyFile
    path: root.frecencyPath
    watchChanges: false
    printErrors: false
    onLoaded: root.frecencyStore = MenuModel.parseFrecency(text())
    onLoadFailed: root.frecencyStore = ({})
  }

  FileView {
    id: defaultMenuFile
    path: root.defaultMenuPath
    watchChanges: true
    printErrors: false
    onLoaded: { root.defaultMenuItems = MenuModel.keepMenuRows(root.defaultMenuItems, text(), true); root.defaultMenuSettled = true; root.rebuildItemsFromSources() }
    onLoadFailed: { root.defaultMenuSettled = true; if (root.userMenuSettled) root.evaluateGuards() }
    onFileChanged: reload()
  }

  FileView {
    id: userMenuFile
    path: root.userMenuPath
    watchChanges: true
    printErrors: false
    onLoaded: { root.userMenuItems = MenuModel.keepMenuRows(root.userMenuItems, text(), false); root.userMenuSettled = true; root.rebuildItemsFromSources() }
    onLoadFailed: { root.userMenuItems = []; root.userMenuSettled = true; root.rebuildItemsFromSources() }
    onFileChanged: reload()
  }

  FileView {
    id: languageFile
    path: root.languagePath
    watchChanges: true
    printErrors: false
    onLoaded: root.setLanguage(text())
    onLoadFailed: root.setLanguage("")
    onFileChanged: reload()
  }

  FileView {
    id: menuCatalogFile
    path: root.omarchyPath + "/default/i18n/" + root.language + "/menu.json"
    watchChanges: true
    printErrors: false
    onLoaded: { root.menuCatalog = root.parseCatalog(text()); root.rebuildItemsFromSources(true) }
    onLoadFailed: { root.menuCatalog = ({}); root.rebuildItemsFromSources(true) }
    onFileChanged: reload()
  }

  property var whenResults: ({})
  property var checkedResults: ({})
  property var disabledResults: ({})
  property bool guardsPending: false

  function evaluateGuards() {
    if (guardProc.running || guardProc.activeRun) {
      root.guardsPending = true
      return
    }
    root.guardsPending = false

    var script = MenuModel.guardScript(root.items)
    if (!script) {
      root.whenResults = ({})
      root.checkedResults = ({})
      root.disabledResults = ({})
      return
    }
    guardProc.collected = ""
    guardProc.outputBytes = 0
    guardProc.overflowed = false
    guardProc.aborted = false
    guardProc.activeRun = true
    guardProc.command = root.boundedBashCommand(Math.ceil(root.guardTimeoutMs / 1000), script)
    guardTimer.restart()
    guardProc.running = true
  }

  Timer {
    id: guardTimer
    interval: root.guardTimeoutMs + 500
    repeat: false
    onTriggered: guardProc.abortRun()
  }

  Process {
    id: guardProc
    property string collected: ""
    property int outputBytes: 0
    property bool overflowed: false
    property bool aborted: false
    property bool activeRun: false

    function abortRun() {
      if (!activeRun) return
      aborted = true
      collected = ""
      guardTimer.stop()
      running = false
      Qt.callLater(function() { guardProc.finishRun(-1, -1) })
    }

    function finishRun(exitCode, exitStatus) {
      if (!activeRun) return
      activeRun = false
      guardTimer.stop()
      var ok = !aborted && !overflowed && exitCode === 0 && exitStatus === 0
      var data = ok ? collected : ""
      collected = ""
      outputBytes = 0
      if (!ok) {
        if (root.guardsPending) Qt.callLater(function() { root.evaluateGuards() })
        return
      }

      var nextWhen = ({})
      var nextChecked = ({})
      var nextDisabled = ({})
      var lines = data.split("\n")
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (!line) continue
        var colon = line.lastIndexOf(":")
        if (colon < 0) continue
        var value = line.substring(colon + 1) === "1"
        var rest = line.substring(0, colon)
        var tagAt = rest.lastIndexOf(":")
        if (tagAt < 0) continue
        var id = rest.substring(0, tagAt)
        var tag = rest.substring(tagAt + 1)
        if (tag === "w") nextWhen[id] = value
        else if (tag === "c") nextChecked[id] = value
        else if (tag === "d") nextDisabled[id] = value
      }
      root.whenResults = nextWhen
      root.checkedResults = nextChecked
      root.disabledResults = nextDisabled
      root.paletteTabs = root.computePaletteTabs()
      if (root.opened) root.rebuildDisplay()
      if (root.guardsPending) Qt.callLater(function() { root.evaluateGuards() })
    }

    stdout: SplitParser {
      onRead: function(data) {
        if (!guardProc.activeRun || guardProc.aborted || guardProc.overflowed) return
        guardProc.outputBytes += root.utf8ByteLength(data) + 1
        if (guardProc.outputBytes > root.runnerMaxOutputBytes) {
          guardProc.overflowed = true
          guardProc.abortRun()
          return
        }
        guardProc.collected += data + "\n"
      }
    }
    onExited: function(exitCode, exitStatus) {
      guardProc.finishRun(exitCode, exitStatus)
    }
  }

  OverlayWindow {
    id: panel

    readonly property bool openTarget: root.opened && root.rowsLoaded && panel.contentRevealed
    property real openProgress: openTarget ? 1 : 0
    Behavior on openProgress {
      id: openBehavior
      enabled: !Style.reduceMotion
      NumberAnimation {
        duration: Style.duration(openBehavior.targetValue > 0 ? 260 : 200)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    property bool heightLive: false
    Timer {
      id: resizeSettle
      interval: 60
      onTriggered: panel.heightLive = root.opened && panel.contentRevealed
    }
    onOpenTargetChanged: {
      if (openTarget) resizeSettle.restart()
      else {
        resizeSettle.stop()
        heightLive = false
      }
    }

    function resetPresentation() {
      cardTop = -1
      maxRowsHeight = -1
      heightLive = false
      resizeSettle.stop()
      navTransition.stop()
      listContainer.navOffset = 0
      listContainer.navOpacity = 1
    }

    shown: (root.opened && root.rowsLoaded) || openProgress > 0
    shownKeyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-menu"
    Region { id: noInputRegion }
    mask: root.opened ? null : noInputRegion

    // Command palette anchors calmly in the upper third so typing and
    // switching categories grows downward without jumping the search input.
    property int cardTop: -1
    property int maxRowsHeight: -1
    readonly property int paletteTop: Math.max(Style.gapsOut, Math.round(height * 0.16))
    readonly property int centeredTop: Math.max(Style.gapsOut, Math.round((height - root.cardHeight) / 2))
    readonly property int effectiveCardTop: root.dmenuActive
      ? (cardTop >= 0 ? cardTop : centeredTop)
      : paletteTop

    function freezeCardTop() {
      if (!root.dmenuActive) return
      if (root.mode === "keybindings" && !root.keybindingsLoaded) return
      if (shown && cardTop < 0) {
        cardTop = effectiveCardTop
        maxRowsHeight = root.visibleRowsHeight
      }
    }

    onShownChanged: if (!shown) {
      resetPresentation()
      root.filterText = ""
    }
    onTargetScreenChanged: { cardTop = -1; maxRowsHeight = -1 }

    // Scrim backdrop with soft opacity ramp.
    Rectangle {
      anchors.fill: parent
      color: root.scrim
      opacity: panel.openProgress
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.opened
      onClicked: root.cancel()
    }

    BorderSurface {
      id: card
      readonly property int targetHeight: Math.min(root.cardHeight, panel.height - Style.gapsOut - panel.effectiveCardTop)
      property real drawnWidth: root.cardWidth
      property real drawnHeight: targetHeight
      Behavior on drawnWidth {
        enabled: panel.heightLive && !Style.reduceMotion
        NumberAnimation {
          duration: Style.duration(240)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }
      Behavior on drawnHeight {
        enabled: panel.heightLive && !Style.reduceMotion
        NumberAnimation {
          duration: Style.duration(240)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      width: drawnWidth
      height: drawnHeight
      radius: Math.max(root.cornerRadius, Style.space(12))
      anchors.horizontalCenter: parent.horizontalCenter
      y: panel.effectiveCardTop
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin
      opacity: panel.openProgress
      transform: [
        Scale {
          origin.x: card.width / 2
          origin.y: card.height / 2
          xScale: 0.965 + 0.035 * panel.openProgress
          yScale: 0.965 + 0.035 * panel.openProgress
        },
        Translate {
          y: Math.round((1 - panel.openProgress) * Style.space(10))
        }
      ]

      // Subtle inner sheen along the top edge for tactile card depth.
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: card.borderLeft + card.radius * 0.5
        anchors.rightMargin: card.borderRight + card.radius * 0.5
        anchors.topMargin: card.borderTop
        height: 1
        color: Util.alpha(root.foreground, 0.1)
      }

      MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton
        onClicked: function(mouse) {
          if (!root.deleteConfirmOpen && (mouse.button === Qt.RightButton || mouse.button === Qt.BackButton)) {
            root.goBack()
          }
        }
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        z: root.deleteConfirmOpen ? 20 : 0

        Keys.onReleased: function(event) {
          if (event.key === Qt.Key_Alt) root.altHeld = false
          if (event.key === Qt.Key_Control) root.ctrlHeld = false
        }

        Keys.onPressed: function(event) {
          root.altHeld = event.key === Qt.Key_Alt || (event.modifiers & Qt.AltModifier) !== 0
          root.ctrlHeld = event.key === Qt.Key_Control || (event.modifiers & Qt.ControlModifier) !== 0

          if (root.deleteConfirmOpen) {
            deleteConfirm.handleKey(event)
            event.accepted = true
            return
          }

          // Quick-launch Ctrl+1..9
          if ((event.modifiers & Qt.ControlModifier) !== 0 && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            var quickIdx = event.key - Qt.Key_1
            if (quickIdx < displayModel.count && root.rowSelectable(quickIdx)) {
              root.selectedIndex = quickIdx
              root.cursorActive = true
              root.activateIndex(quickIdx, null, (event.modifiers & Qt.AltModifier) !== 0)
            }
            event.accepted = true
            return
          }

          // Ctrl+L clears filter cleanly
          if ((event.modifiers & Qt.ControlModifier) !== 0 && event.key === Qt.Key_L && root.filterText) {
            root.setFilter("")
            event.accepted = true
            return
          }

          if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            if (!root.dmenuActive) {
              var back = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) !== 0
              root.cycleTab(back ? -1 : 1)
            }
            event.accepted = true
            return
          }

          if (event.key === Qt.Key_Delete) {
            root.requestDeleteSelected()
            event.accepted = true
          } else if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else root.cancel()
            event.accepted = true
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
            event.accepted = true
          } else if ((event.key === Qt.Key_Backspace || Util.readingKey(event) === Qt.Key_Left) && !root.filterText) {
            root.goBack()
            event.accepted = true
          } else if (event.key === Qt.Key_Up) {
            root.select(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Down) {
            root.select(1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageUp) {
            root.select(-7)
            event.accepted = true
          } else if (event.key === Qt.Key_PageDown) {
            root.select(7)
            event.accepted = true
          } else if (Util.readingKey(event) === Qt.Key_Right) {
            if (!root.dmenuActive && root.cursorActive && root.selectedIndex >= 0 && root.selectedIndex < displayModel.count) {
              var rightRow = displayModel.get(root.selectedIndex)
              if (rightRow && (rightRow.kind === "menu" || rightRow.kind === "link")) {
                root.activateIndex(root.selectedIndex, null, false)
              }
            }
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            var altNow = (event.modifiers & Qt.AltModifier) !== 0
            if (root.dmenuActive) {
              if (root.mode === "input") root.applyDmenuSelection(root.filterText)
              else if (displayModel.count > 0) root.activateIndex(root.cursorActive ? root.selectedIndex : 0, null, altNow)
            } else if (root.cursorActive) root.activateIndex(root.selectedIndex, null, altNow)
            else root.settleCursor()
            event.accepted = true
          }
        }

        ConfirmDialog {
          id: deleteConfirm
          anchors.fill: parent
          opened: root.deleteConfirmOpen
          z: 10
          message: Commons.I18n.t("common.uninstallConfirm").arg((root.deleteTarget && root.deleteTarget.label) || "")
          confirmText: Commons.I18n.t("common.uninstall")
          background: root.background
          foreground: root.foreground
          scrim: root.scrim
          selectedBackground: root.selectedBackground
          selectedText: root.selectedText
          fontFamily: root.fontFamily
          cornerRadius: root.cornerRadius
          onCanceled: root.cancelDelete()
          onConfirmed: root.confirmDelete()
        }
      }

      Column {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: root.contentSpacing
        clip: Math.abs(card.drawnHeight - card.targetHeight) > 0.5 || Math.abs(card.drawnWidth - root.cardWidth) > 0.5

        // ------------------------------------------------------- Search Bar
        Item {
          width: parent.width
          height: root.headerHeight

          PanelActionButton {
            id: backButton
            visible: !root.dmenuActive && !root.showTabsRow && root.activeMenu !== "root"
            enabled: !root.deleteConfirmOpen
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            iconText: Commons.I18n.rightToLeft ? "→" : "←"
            tooltipText: Commons.I18n.t("common.back")
            foreground: root.foreground
            hoverColor: root.selectedText
            fontFamily: root.fontFamily
            fontSize: Style.font.title
            onClicked: root.goBack()
          }

          Text {
            id: searchGlyph
            textFormat: Text.PlainText
            visible: !backButton.visible
            anchors.left: parent.left
            anchors.leftMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            text: root.toolModeBadge === "CALC" ? "󰃬"
                : (root.toolModeBadge === "CONV" ? "󰑁"
                : (root.toolModeBadge === "SHELL" ? ""
                : (root.toolModeBadge === "WEB" || root.toolModeBadge === "URL" ? "󰖟" : "󰍉")))
            color: root.toolModeBadge ? root.accent : Util.alpha(root.foreground, 0.55)
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
            Behavior on color { ColorAnimation { duration: Style.duration(140) } }
          }

          Rectangle {
            id: modePill
            visible: !!root.toolModeBadge && !root.dmenuActive
            anchors.right: clearButton.visible ? clearButton.left : parent.right
            anchors.rightMargin: clearButton.visible ? Style.space(6) : Style.space(2)
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(20)
            width: modePillText.implicitWidth + Style.space(12)
            radius: Math.min(Style.space(6), height / 2)
            color: Util.alpha(root.accent, 0.16)
            border.width: 1
            border.color: Util.alpha(root.accent, 0.45)

            Text {
              id: modePillText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.toolModeBadge
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
            }
          }

          PanelActionButton {
            id: clearButton
            visible: root.filterText.length > 0 && !root.deleteConfirmOpen
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: "󰅖"
            tooltipText: "Clear (Ctrl+L)"
            foreground: Util.alpha(root.foreground, 0.55)
            hoverColor: root.foreground
            fontFamily: root.fontFamily
            fontSize: Style.font.body
            onClicked: {
              root.setFilter("")
              filterInput.forceActiveFocus()
            }
          }

          FilterInput {
            id: filterInput
            anchors.left: backButton.visible ? backButton.right : searchGlyph.right
            anchors.leftMargin: Style.space(10)
            anchors.right: modePill.visible ? modePill.left : (clearButton.visible ? clearButton.left : parent.right)
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            keyHandler: keyCatcher
            readOnly: root.deleteConfirmOpen
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title + Style.space(1)
            onTextChanged: if (text !== root.filterText) root.setFilter(text)
          }

          Text {
            textFormat: Text.PlainText
            anchors.fill: filterInput
            verticalAlignment: Text.AlignVCenter
            visible: !root.filterText && !filterInput.preeditText
            text: root.dmenuActive
              ? (root.dmenuPrompt + "…")
              : (root.activeMenu === "root"
                  ? "Search apps, actions, math, >cmd, ?web…"
                  : ("Search " + ((root.item(root.activeMenu) ? (root.item(root.activeMenu).title || root.item(root.activeMenu).label) : "menu")) + "…"))
            color: root.foreground
            opacity: 0.48
            font.family: root.fontFamily
            font.pixelSize: Style.font.title + Style.space(1)
            elide: Text.ElideRight
          }
        }

        // ----------------------------------------- Category Tabs / Breadcrumb
        Item {
          width: parent.width
          height: root.stripHeight
          visible: root.showingStrip

          ListView {
            id: tabStrip
            anchors.fill: parent
            visible: root.showTabsRow
            orientation: ListView.Horizontal
            spacing: Style.space(3)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.paletteTabs

            delegate: Rectangle {
              required property var modelData
              readonly property bool active: root.activeMenu === modelData.id
              width: tabRow.implicitWidth + Style.space(12)
              height: root.stripHeight - Style.space(4)
              y: Math.round((tabStrip.height - height) / 2)
              radius: Math.min(root.cornerRadius, Style.space(7))
              color: active
                ? Util.alpha(root.accent, 0.18)
                : (tabHover.hovered ? Util.alpha(root.foreground, 0.08) : Util.alpha(root.foreground, 0.03))
              border.width: 1
              border.color: active
                ? Util.alpha(root.accent, 0.5)
                : Util.alpha(root.foreground, tabHover.hovered ? 0.18 : 0.08)

              Behavior on color { ColorAnimation { duration: Style.duration(140) } }
              Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }

              Row {
                id: tabRow
                anchors.centerIn: parent
                spacing: Style.space(4)

                Text {
                  textFormat: Text.PlainText
                  visible: modelData.icon.length > 0
                  text: modelData.icon
                  color: active ? root.accent : Util.alpha(root.foreground, 0.65)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: active ? root.selectedText : Util.alpha(root.foreground, 0.82)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: active ? Font.DemiBold : Font.Normal
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              HoverHandler { id: tabHover }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.selectTab(modelData.id)
              }
            }
          }

          Row {
            visible: root.showBreadcrumbRow
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            Repeater {
              model: root.breadcrumbs
              delegate: Row {
                required property int index
                required property var modelData
                readonly property bool isLast: index === root.breadcrumbs.length - 1
                spacing: Style.space(4)

                Text {
                  textFormat: Text.PlainText
                  visible: index > 0
                  text: Commons.I18n.rightToLeft ? "‹" : "›"
                  color: Util.alpha(root.foreground, 0.38)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                  height: root.stripHeight - Style.space(6)
                  width: crumbText.implicitWidth + Style.space(12)
                  radius: Math.min(root.cornerRadius, Style.space(6))
                  color: crumbHover.hovered && !isLast ? Util.alpha(root.foreground, 0.08) : (isLast ? Util.alpha(root.accent, 0.14) : "transparent")
                  anchors.verticalCenter: parent.verticalCenter

                  Text {
                    id: crumbText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData.label
                    color: isLast ? root.accent : Util.alpha(root.foreground, 0.7)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.weight: isLast ? Font.DemiBold : Font.Normal
                  }

                  HoverHandler { id: crumbHover }
                  MouseArea {
                    anchors.fill: parent
                    enabled: !isLast
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectTab(modelData.id)
                  }
                }
              }
            }
          }
        }

        // Hairline divider below search / tabs.
        Rectangle {
          width: parent.width
          height: 1
          visible: root.mode !== "input"
          color: Util.alpha(root.foreground, 0.1)
        }

        // ----------------------------------------------------- Results List
        Item {
          id: listContainer
          width: parent.width
          height: root.visibleRowsHeight
          visible: root.mode !== "input"
          clip: true
          property real navOffset: 0
          property real navOpacity: 1

          ParallelAnimation {
            id: navTransition
            NumberAnimation {
              target: listContainer
              property: "navOffset"
              to: 0
              duration: Style.duration(220)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
            }
            NumberAnimation {
              target: listContainer
              property: "navOpacity"
              from: 0.35
              to: 1
              duration: Style.duration(220)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
            }
          }

          ListView {
            id: resultList
            anchors.fill: parent
            opacity: listContainer.navOpacity
            transform: Translate { x: listContainer.navOffset }
            model: displayModel
            clip: true
            spacing: root.rowSpacing
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              target: null
              onWheel: function(event) { Util.wheelScroll(resultList, event, root.baseRowHeight * 3) }
            }

            section.property: "section"
            section.criteria: ViewSection.FullString
            section.delegate: Item {
              required property string section
              readonly property string label: root.sectionLabel(section)
              width: ListView.view ? ListView.view.width : 0
              height: root.sectionHeaderHeight(section)
              visible: label.length > 0

              Row {
                id: sectionHeaderRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                Text {
                  id: sectionTitleText
                  textFormat: Text.PlainText
                  text: label
                  color: Util.alpha(root.foreground, 0.45)
                  font.family: root.fontFamily
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.weight: Font.DemiBold
                  font.letterSpacing: 0.8
                  anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                  height: 1
                  width: Math.max(0, sectionHeaderRow.width - sectionTitleText.implicitWidth - Style.space(8))
                  color: Util.alpha(root.foreground, 0.08)
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }

            delegate: BorderSurface {
              id: row
              required property int index
              required property string itemId
              required property string kind
              required property string icon
              required property string iconFont
              required property string appIcon
              required property string appId
              required property string label
              required property string target
              required property string detail
              required property string path
              required property string action
              required property int childCount
              required property bool disabled
              required property string shortcut
              required property string toolKind

              readonly property bool hasCursor: root.cursorActive && row.index === root.selectedIndex
              readonly property bool isApp: row.kind === "app"
              readonly property bool isTool: row.kind === "tool"
              readonly property bool twoLine: root.showsTwoLines(row.kind, row.itemId, row.detail)
              readonly property bool hasIcon: row.icon.length > 0 || row.isApp
              readonly property var altVariant: root.altHeld && row.kind === "action" ? root.altVariantFor(row.itemId) : null
              readonly property string displayShortcut: root.ctrlHeld && row.index < 9 && !row.disabled
                ? String(row.index + 1)
                : row.shortcut

              width: ListView.view ? ListView.view.width : 0
              height: twoLine ? root.detailRowHeight : root.baseRowHeight
              opacity: row.disabled ? 0.4 : 1
              radius: Math.min(root.cornerRadius, Style.space(8))
              color: row.hasCursor ? root.selectedBackground : "transparent"
              borderSpec: row.hasCursor ? root.selectedBorderSpec : Border.none()

              // Crisp left accent bar marking the active selection.
              Rectangle {
                visible: row.hasCursor
                width: Math.max(2, Style.space(3))
                height: Math.max(Style.space(16), parent.height - Style.space(14))
                radius: width / 2
                color: root.accent
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: iconText
                textFormat: Text.PlainText
                visible: row.hasIcon && !row.isApp
                readonly property string glyphFont: row.altVariant ? row.altVariant.iconFont : row.iconFont
                text: row.altVariant ? row.altVariant.icon : row.icon
                color: row.isTool ? root.accent : (row.hasCursor ? root.selectedText : Util.alpha(root.foreground, 0.85))
                font.family: glyphFont.length > 0 ? glyphFont : root.fontFamily
                font.pixelSize: Style.font.iconLarge
                width: Style.space(28)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.space(11)
                anchors.verticalCenter: parent.verticalCenter

                TextMetrics {
                  id: iconMetrics
                  font.family: iconText.font.family
                  font.pixelSize: iconText.font.pixelSize * 100
                  text: iconText.text
                }
                transform: Translate {
                  x: Math.round((iconMetrics.advanceWidth / 2 - (iconMetrics.tightBoundingRect.x + iconMetrics.tightBoundingRect.width / 2)) / 100)
                }
              }

              Image {
                id: appIconImage
                visible: row.isApp
                width: Style.space(22)
                height: Style.space(22)
                fillMode: Image.PreserveAspectFit
                sourceSize.width: width * Screen.devicePixelRatio
                sourceSize.height: height * Screen.devicePixelRatio
                source: row.isApp && root.appLibrary ? root.appLibrary.iconSource(row.appIcon) : ""
                asynchronous: true
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.space(11) + (Style.space(28) - width) / 2
                anchors.verticalCenter: parent.verticalCenter
              }

              HoverHandler { id: rowHover }

              // Compact content layout: 2-line for apps/tools/dmenu/snapshots,
              // dense 1-line with inline muted parent path for menu & action rows.
              Item {
                id: contentArea
                anchors.left: row.hasIcon ? iconText.right : parent.left
                anchors.leftMargin: row.hasIcon ? Style.space(8) : root.rowReservedBorderLeft + Style.space(16)
                anchors.right: rightCluster.left
                anchors.rightMargin: Style.space(8)
                anchors.top: parent.top
                anchors.bottom: parent.bottom

                Row {
                  visible: !row.twoLine
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(8)

                  Text {
                    id: singleLabel
                    textFormat: Text.PlainText
                    text: row.altVariant ? root.labelFor(row.altVariant) : row.label
                    color: row.hasCursor ? root.selectedText : root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body + Style.space(1)
                    font.weight: row.hasCursor ? Font.Medium : Font.Normal
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, parent.width)
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    textFormat: Text.PlainText
                    visible: !!row.detail && singleLabel.width + Style.space(32) < parent.width
                    text: Commons.I18n.rightToLeft && row.kind !== "dmenu" ? row.detail.replace(/ › /g, " ‹ ") : row.detail
                    color: root.foreground
                    opacity: row.hasCursor ? 0.62 : 0.44
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                    width: Math.max(0, parent.width - singleLabel.width - Style.space(8))
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                Column {
                  visible: row.twoLine
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(1)

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: row.altVariant ? root.labelFor(row.altVariant) : row.label
                    color: row.isTool && row.hasCursor ? root.accent : (row.hasCursor ? root.selectedText : root.foreground)
                    font.family: root.fontFamily
                    font.pixelSize: row.isTool ? Style.font.heading : (Style.font.body + Style.space(1))
                    font.weight: row.isTool || row.hasCursor ? Font.Medium : Font.Normal
                    elide: Text.ElideRight
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: Commons.I18n.rightToLeft && row.kind !== "dmenu" ? row.detail.replace(/ › /g, " ‹ ") : row.detail
                    color: root.foreground
                    opacity: root.isSnapshotRow(row.itemId) ? 0.78 : (row.hasCursor ? 0.64 : 0.48)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                }
              }

              // Right cluster: uninstall icon (hover on apps), shortcut keycap, submenu chevron.
              Row {
                id: rightCluster
                anchors.right: parent.right
                anchors.rightMargin: root.rowReservedBorderRight + Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)

                PanelActionButton {
                  id: uninstallButton
                  visible: row.isApp && !row.disabled && row.hasCursor && rowHover.hovered && !root.deleteConfirmOpen
                  iconText: "󰆴"
                  tooltipText: Commons.I18n.t("common.uninstall")
                  foreground: Util.alpha(root.selectedText, 0.6)
                  hoverColor: Commons.Color.urgent
                  fontFamily: root.fontFamily
                  anchors.verticalCenter: parent.verticalCenter
                  onClicked: root.requestDeleteSelected()
                }

                Rectangle {
                  visible: row.displayShortcut.length > 0
                  height: Style.space(20)
                  width: shortcutText.implicitWidth + Style.space(10)
                  radius: Math.min(Style.space(5), height / 2)
                  color: root.ctrlHeld && row.index < 9
                    ? Util.alpha(root.accent, 0.2)
                    : Util.alpha(root.foreground, row.hasCursor ? 0.12 : 0.06)
                  border.width: 1
                  border.color: root.ctrlHeld && row.index < 9
                    ? Util.alpha(root.accent, 0.5)
                    : Util.alpha(root.foreground, row.hasCursor ? 0.22 : 0.1)
                  anchors.verticalCenter: parent.verticalCenter

                  Text {
                    id: shortcutText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: row.displayShortcut
                    color: root.ctrlHeld && row.index < 9 ? root.accent : Util.alpha(root.foreground, row.hasCursor ? 0.85 : 0.6)
                    font.family: root.fontFamily
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.weight: Font.Medium
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  visible: row.kind === "menu" || row.kind === "link"
                  text: Commons.I18n.rightToLeft ? "‹" : "›"
                  color: row.hasCursor ? root.selectedText : root.foreground
                  opacity: row.hasCursor ? 0.65 : 0.34
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.heading
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: mouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: row.disabled ? Qt.ArrowCursor : Qt.PointingHandCursor
                onEntered: root.selectFromPointer(row.index, row, { x: mouseArea.mouseX, y: mouseArea.mouseY })
                onPositionChanged: function(mouse) { root.selectFromPointer(row.index, row, mouse) }
                onClicked: function(mouse) {
                  if (row.disabled) return
                  var altNow = (mouse.modifiers & Qt.AltModifier) !== 0
                  root.altHeld = altNow
                  root.cursorActive = true
                  root.selectedIndex = row.index
                  root.activateIndex(row.index, mouseArea.mapToItem(null, mouse.x, mouse.y), altNow)
                }
              }
            }
          }

          // Edge scroll scrims.
          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.min(Style.space(22), parent.height / 2)
            visible: opacity > 0
            opacity: resultList.contentHeight > resultList.height
              ? Math.max(0, Math.min(1, (resultList.contentY - resultList.originY) / height))
              : 0
            gradient: Gradient {
              GradientStop { position: 0; color: root.background }
              GradientStop { position: 1; color: Util.alpha(root.background, 0) }
            }
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.min(Style.space(22), parent.height / 2)
            visible: opacity > 0
            opacity: resultList.contentHeight > resultList.height
              ? Math.max(0, Math.min(1, (resultList.originY + resultList.contentHeight - resultList.height - resultList.contentY) / height))
              : 0
            gradient: Gradient {
              GradientStop { position: 0; color: Util.alpha(root.background, 0) }
              GradientStop { position: 1; color: root.background }
            }
          }

          Column {
            anchors.centerIn: parent
            spacing: Style.space(6)
            visible: displayModel.count === 0 && root.mode !== "input" && !(root.mode === "keybindings" && keybindingsProc.running && !root.keybindingsLoaded)

            Text {
              text: root.toolModeBadge === "SHELL" ? "" : (root.toolModeBadge === "WEB" ? "󰖟" : "󰈉")
              color: root.accent
              opacity: 0.78
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge * 0.75
              horizontalAlignment: Text.AlignHCenter
              width: Style.space(320)
            }

            Text {
              textFormat: Text.PlainText
              text: root.toolModeBadge === "SHELL"
                ? "Type a shell command to run…"
                : (root.toolModeBadge === "WEB"
                    ? "Type a query to search the web…"
                    : (root.filterText ? Commons.I18n.t("common.noMatchesFor").arg(root.filterText) : Commons.I18n.t("menu.nothingHere")))
              color: root.foreground
              opacity: 0.65
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              width: Style.space(360)
            }
          }
        }

        // ----------------------------------------------------- Hints Footer
        Rectangle {
          width: parent.width
          height: 1
          visible: root.showingFooter
          color: Util.alpha(root.foreground, 0.08)
        }

        Item {
          id: footerBar
          width: parent.width
          height: root.footerHeight
          visible: root.showingFooter
          clip: true

          readonly property var activeHints: {
            if (root.mode === "keybindings") return [
              { k: "↵", l: "Run" },
              { k: "Ctrl+1-9", l: "Quick" },
              { k: "Esc", l: "Close" }
            ]
            if (root.dmenuActive) return [
              { k: "↵", l: root.dmenuMultiple ? "Toggle / Apply" : "Select" },
              { k: "Esc", l: "Cancel" }
            ]
            if (root.toolModeBadge === "SHELL") return [
              { k: "↵", l: "Terminal" },
              { k: "Alt+↵", l: "Background" },
              { k: "Esc", l: "Clear" }
            ]
            if (root.toolModeBadge === "CALC" || root.toolModeBadge === "CONV") return [
              { k: "↵", l: "Copy" },
              { k: "Tab", l: "Category" },
              { k: "Esc", l: "Clear" }
            ]
            return [
              { k: "↵", l: "Open" },
              { k: "Tab", l: "Category" },
              { k: "←", l: "Back" },
              { k: "Ctrl+1-9", l: "Quick" },
              { k: "Esc", l: root.filterText ? "Clear" : "Close" }
            ]
          }

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(12)

            Repeater {
              model: footerBar.activeHints
              delegate: Row {
                required property var modelData
                spacing: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                  height: Style.space(18)
                  width: hintKey.implicitWidth + Style.space(8)
                  radius: Math.min(Style.space(4), height / 2)
                  color: Util.alpha(root.foreground, 0.07)
                  border.width: 1
                  border.color: Util.alpha(root.foreground, 0.14)
                  anchors.verticalCenter: parent.verticalCenter

                  Text {
                    id: hintKey
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData.k
                    color: Util.alpha(root.foreground, 0.78)
                    font.family: root.fontFamily
                    font.pixelSize: Math.max(9, Style.font.caption - 1)
                    font.weight: Font.Medium
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData.l
                  color: Util.alpha(root.foreground, 0.5)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: !root.dmenuActive && displayModel.count > 0
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            text: displayModel.count + (displayModel.count === 1 ? " item" : " items")
            color: Util.alpha(root.foreground, 0.4)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
