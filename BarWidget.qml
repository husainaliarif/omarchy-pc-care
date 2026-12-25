import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.husainaliarif.pc-care"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Caches that cost something to lose start unticked.
  readonly property var optIn: ["shaders", "gradle", "android-studio", "pacman", "trash", "steam-shaders", "logs", "removed-packages"]
  readonly property string script: localPath("pc-clean.sh")
  readonly property string toolsScript: localPath("pc-tools.sh")
  readonly property var tabs: ["clean", "storage", "apps", "startup", "running"]

  property string tab: "clean"
  // The last answer for each of the other tabs, null until there is one.
  property var storageItems: null
  property real storageTotal: 0
  property var appItems: null
  property var startupItems: null
  property var runningItems: null
  // Apps told to close and when, left out of the list while they do.
  property var closing: ({})
  readonly property var openItems: (runningItems || []).filter(function(item) { return root.closing[item.id] === undefined })
  property string toolError: ""
  property bool deep: false

  property bool popupOpen: false
  property bool confirming: false
  property bool scanned: false
  property var items: []
  property var picked: ({})
  property real diskFree: 0
  property real diskTotal: 0
  property real cleaned: 0
  property string message: ""
  // Set when a clean ends behind a closed popup, so its result is still shown.
  property bool unseen: false
  property bool failed: false

  // Gigabytes at which the broom turns red; 0 never does and never scans alone.
  readonly property var remindSteps: [0, 2, 5, 10, 20]
  property var remindChoice: undefined
  readonly property real remindAt: {
    var value = Number(remindChoice === undefined ? setting("remindAtGb", 5) : remindChoice)
    return isFinite(value) && value > 0 ? value : 0
  }
  readonly property var shown: items.filter(function(item) { return root.deep || !item.deep })
  readonly property real found: sum(shown)
  readonly property real everyday: sum(items.filter(function(item) { return !item.deep }))
  readonly property real deepSize: sum(items.filter(function(item) { return item.deep }))
  readonly property bool over: remindAt > 0 && everyday >= remindAt * 1073741824

  readonly property bool opened: popupOpen
  readonly property bool working: scanProc.running || cleanProc.running
  readonly property var chosen: shown.filter(function(item) { return root.isPicked(item) })
  readonly property real chosenSize: sum(chosen)
  readonly property bool trashChosen: chosen.some(function(item) { return item.id === "trash" })

  function localPath(name) {
    return decodeURIComponent(String(Qt.resolvedUrl(name)).replace(/^file:\/\//, ""))
  }

  function show(name) {
    tab = name
    confirming = false
    toolError = ""
    refresh()
  }

  function refresh() {
    if (tab === "clean") scan()
    else load()
  }

  function load() {
    if (tab === "clean" || loadProc.running) return
    loadProc.kind = tab
    loadProc.command = ["bash", toolsScript, tab]
    loadProc.running = true
  }

  function showLoaded(kind, raw) {
    try {
      var result = JSON.parse(raw)
      if (kind === "storage") { storageTotal = result.total; storageItems = result.items }
      else if (kind === "apps") appItems = result.items
      else if (kind === "startup") startupItems = result.items
      else { runningItems = result.items; checkClosing() }
    } catch (e) {
      toolError = strings.t("error.load")
    }
  }

  function act(args) {
    if (actProc.running) return
    toolError = ""
    actProc.command = ["bash", toolsScript].concat(args)
    actProc.running = true
  }

  function closeApp(id) {
    toolError = ""
    var next = Object.assign({}, closing)
    next[id] = Date.now()
    closing = next
    Quickshell.execDetached(["bash", toolsScript, "close", id])
  }

  // Forgets apps that are gone, and lists those again that did not close: soon
  // when a window is still there, later when the app is only slow to quit.
  function checkClosing() {
    var next = {}
    for (var id in closing) {
      var item = runningItems.find(function(app) { return app.id === id })
      if (!item) continue
      var age = Date.now() - closing[id]
      if (age < (item.windows > 0 ? 5000 : 20000)) next[id] = closing[id]
      else toolError = strings.t("running.still").replace("%1", function() { return root.appName(item.id, item.aliases) })
    }
    closing = next
  }

  function count(key, number) {
    return strings.tn(key, number).replace("%1", Commons.I18n.formatNumber(number, 0))
  }

  function plain(text) {
    return String(text || "").toLowerCase().replace(/[^a-z0-9]/g, "")
  }

  // The app menu's entry for a program. Program names lose their spaces and
  // are cut at 15 letters, so "EpicGamesLaunch" is Epic Games Launcher.
  function entryFor(id) {
    var entry = DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id)
    if (entry) return entry
    var wanted = plain(id)
    if (wanted.length < 5) return null
    return DesktopEntries.applications.values.find(function(app) {
      return root.plain(app.name) === wanted || (id.length >= 15 && root.plain(app.name).indexOf(wanted) === 0)
    }) || null
  }

  function firstEntry(ids) {
    for (var i = 0; i < ids.length; i++) {
      var entry = entryFor(ids[i])
      if (entry) return entry
    }
    return null
  }

  function appName(id, aliases) {
    var revision = DesktopEntries.applications.values.length
    var entry = firstEntry([id].concat(aliases))
    if (entry && entry.name) return entry.name
    return id.replace(/[-_]+/g, " ").replace(/^./, function(letter) { return letter.toUpperCase() })
  }

  function appIcon(id, aliases) {
    var revision = DesktopEntries.applications.values.length
    var entry = firstEntry([id].concat(aliases))
    var icon = entry ? String(entry.icon || "") : ""
    if (icon.charAt(0) === "/") return Util.fileUrl(icon)
    return (icon !== "" && Quickshell.iconPath(icon, true)) || Quickshell.iconPath("application-x-executable", true)
  }

  // Folders are named after programs: ".hermes" is Hermes.
  function storageName(item) {
    if (item.name === "") return strings.t("name." + item.kind)
    if (["appdata", "hidden"].indexOf(item.kind) < 0 || item.name.indexOf(" ") >= 0) return item.name
    return appName(item.name.replace(/^\./, ""), [])
  }

  function storageIcon(item) {
    if (item.kind === "file") return Quickshell.iconPath("text-x-generic", true)
    if (item.kind === "appimage") return Quickshell.iconPath("application-x-executable", true)
    if (item.kind === "sdk-data") return appIcon("android-studio", [])
    if (item.app !== "") return appIcon(item.app, [])
    if (item.kind === "folder" || !entryFor(item.name.replace(/^\./, ""))) return Quickshell.iconPath("folder", true)
    return appIcon(item.name.replace(/^\./, ""), [])
  }

  function installed(app) {
    var revision = DesktopEntries.applications.values.length
    return app !== "" && !!DesktopEntries.byId(app)
  }

  function sum(list) {
    return list.reduce(function(total, item) { return total + item.size }, 0)
  }

  function isPicked(item) {
    if (item.busy) return false
    var choice = picked[item.id]
    return choice === undefined ? optIn.indexOf(item.id) < 0 : choice
  }

  function pick(item) {
    if (item.busy || cleanProc.running) return
    var next = Object.assign({}, picked)
    next[item.id] = !isPicked(item)
    picked = next
    confirming = false
  }

  onSettingsChanged: remindChoice = undefined

  function nextRemind() {
    var later = remindSteps.filter(function(step) { return step > root.remindAt })
    remindChoice = later.length > 0 ? later[0] : 0
    if (bar) bar.run("omarchy bar set " + moduleName + " remindAtGb " + remindChoice + " --json")
  }

  function formatSize(bytes) {
    var gb = bytes / 1073741824
    if (gb >= 1) return strings.t("size.gb").arg(Commons.I18n.formatNumber(gb, gb >= 100 ? 0 : 1))
    return strings.t("size.mb").arg(Commons.I18n.formatNumber(bytes / 1048576, 0))
  }

  function open() {
    if (!unseen) { message = ""; failed = false }
    unseen = false
    popupOpen = true
    toolError = ""
    refresh()
  }

  function close() {
    popupOpen = false
    confirming = false
  }

  function toggle() {
    if (popupOpen) close()
    else open()
  }

  function scan() {
    if (!working) scanProc.running = true
  }

  function clean() {
    confirming = false
    if (working || chosen.length === 0) return
    message = ""
    failed = false
    cleanProc.command = ["bash", script, "clean"].concat(chosen.map(function(item) { return item.id }))
    cleanProc.running = true
  }

  function showScan(raw) {
    try {
      var result = JSON.parse(raw)
      diskFree = Number(result.free) || 0
      cleaned = Number(result.cleaned) || 0
      diskTotal = Number(result.total) || 0
      items = result.items.sort(function(a, b) { return b.size - a.size })
      scanned = true
    } catch (e) {
      message = strings.t("error.scan")
      failed = true
    }
  }

  function showCleaned(raw) {
    try {
      var result = JSON.parse(raw)
      var has = function(status) { return result.results.some(function(r) { return r.status === status }) }
      var key = has("partial") ? "freed.partial" : has("denied") ? "freed.denied" : has("busy") ? "freed.busy" : "freed"
      message = strings.t(key).arg(formatSize(result.freed))
    } catch (e) {
      message = strings.t("error.clean")
      failed = true
    }
    unseen = !popupOpen
    // The process still counts as running until it has exited.
    Qt.callLater(rescanAfterClean)
  }

  function rescanAfterClean() {
    if (cleanProc.running) rescanTimer.start()
    else scan()
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Timer { id: rescanTimer; interval: 50; onTriggered: root.rescanAfterClean() }

  // Caches grow slowly: look shortly after login, then every six hours.
  Timer { interval: 60000; running: root.remindAt > 0 && !root.scanned; onTriggered: root.scan() }
  Timer { interval: 21600000; repeat: true; running: root.remindAt > 0; onTriggered: root.scan() }

  Process {
    id: scanProc
    command: ["bash", root.script, "scan"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.showScan(text) }
  }

  Process {
    id: cleanProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.showCleaned(text) }
  }

  Process {
    id: loadProc
    property string kind: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.showLoaded(loadProc.kind, text) }
    // Another tab was opened while this one was being read.
    onRunningChanged: if (!running && kind !== root.tab) Qt.callLater(root.load)
  }

  Process {
    id: actProc
    onExited: function(exitCode) {
      if (exitCode !== 0) root.toolError = strings.t("error.action")
      if (root.tab === "startup") settle.restart()
    }
  }

  Timer { id: settle; interval: 50; onTriggered: root.load() }
  Timer {
    interval: 1500
    repeat: true
    running: root.popupOpen && root.tab === "running" && Object.keys(root.closing).length > 0
    onTriggered: root.load()
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰃢"
    active: root.over
    tooltipText: root.over ? strings.t("tooltip.over").arg(root.formatSize(root.everyday)) : strings.t("tooltip")
    onPressed: function(mouseButton) { if (mouseButton === Qt.LeftButton) root.toggle() }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(440))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.spacing.xl

      Label { text: strings.t("title"); font.pixelSize: Style.font.subtitle; font.bold: true }

      ButtonGroup {
        options: root.tabs.map(function(name) { return { value: name, label: strings.t("tab." + name) } })
        value: root.tab
        foreground: Commons.Color.popups.text
        onChanged: function(value) { root.show(value) }
      }

      Column {
        width: parent.width
        spacing: Style.spacing.xs

        Label {
          width: parent.width
          text: {
            if (root.tab === "storage") return !root.storageItems ? strings.t("scanning") : strings.t("storage.total").arg(root.formatSize(root.storageTotal))
            if (root.tab === "apps") return !root.appItems ? strings.t("scanning") : strings.t("apps.total").arg(root.formatSize(root.sum(root.appItems)))
            if (root.tab === "startup") return !root.startupItems ? strings.t("scanning") : root.count("startup.count", root.startupItems.filter(function(item) { return item.on }).length)
            if (root.tab === "running") return !root.runningItems ? strings.t("scanning") : strings.t("running.used").arg(root.formatSize(root.sum(root.openItems)))
            return root.scanned ? strings.t("found").arg(root.formatSize(root.found)) : strings.t("scanning")
          }
          font.pixelSize: root.tab === "clean" ? Style.font.display : Style.font.heading
        }
        Label {
          visible: root.tab === "clean" && root.diskTotal > 0
          text: strings.t("disk").arg(root.formatSize(root.diskFree)).arg(root.formatSize(root.diskTotal))
          opacity: 0.65
        }
        Label {
          visible: root.tab === "clean" && root.cleaned > 0
          text: strings.t("cleaned").arg(root.formatSize(root.cleaned))
          opacity: 0.65
        }
        Label {
          visible: ["storage", "apps", "startup"].indexOf(root.tab) >= 0
          text: visible ? strings.t(root.tab + ".note") : ""
          opacity: 0.65
        }
      }

      PanelSeparator { foreground: Commons.Color.popups.text }

      Label {
        visible: text !== ""
        text: root.tab === "clean" && root.scanned && root.items.length === 0 ? strings.t("empty")
          : root.tab === "storage" && root.storageItems && root.storageItems.length === 0 ? strings.t("storage.empty")
          : root.tab === "apps" && root.appItems && root.appItems.length === 0 ? strings.t("apps.empty")
          : root.tab === "startup" && root.startupItems && root.startupItems.length === 0 ? strings.t("startup.empty")
          : root.tab === "running" && root.runningItems && root.openItems.length === 0 ? strings.t("running.empty")
          : ""
      }

      Flickable {
        id: list
        visible: rows.implicitHeight > 0
        width: parent.width
        height: Math.min(rows.implicitHeight, Style.space(400))
        contentHeight: rows.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
          id: rows
          width: list.width

          Repeater {
            model: root.tab === "clean" ? root.shown : []
            ListRow {
              required property var modelData
              readonly property bool ticked: root.isPicked(modelData)
              width: rows.width
              opacity: modelData.busy ? 0.5 : 1
              mark: ticked ? "󰄲" : "󰄱"
              markColor: ticked ? Commons.Color.accent : Commons.Color.popups.text
              title: strings.t(modelData.id)
              hint: strings.t(modelData.busy ? "busy" : modelData.id + ".hint")
              value: root.formatSize(modelData.size)
              clickable: !modelData.busy
              onClicked: root.pick(modelData)
            }
          }

          Repeater {
            model: root.tab === "storage" && root.storageItems ? ["games", "files", "apps"] : []
            Column {
              id: group
              required property string modelData
              readonly property var members: (root.storageItems || []).filter(function(item) { return item.group === group.modelData })
              visible: members.length > 0
              width: rows.width

              Item {
                width: parent.width
                height: Style.space(30)
                Label {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.spacing.sm
                  anchors.verticalCenter: parent.verticalCenter
                  text: strings.t("storage." + group.modelData)
                  font.bold: true
                }
              }

              Repeater {
                model: group.members
                ListRow {
                  id: storageRow
                  required property var modelData
                  readonly property bool managed: root.installed(modelData.app)
                  width: rows.width
                  icon: root.storageIcon(modelData)
                  title: root.storageName(modelData)
                  hint: modelData.kind === "file" ? modelData.folder : strings.t("kind." + modelData.kind)
                  hintIsPath: modelData.kind === "file"
                  value: root.formatSize(modelData.size)
                  share: modelData.size / Math.max(1, root.storageItems[0].size)
                  Button {
                    text: strings.t(storageRow.managed ? "storage.open" : "storage.show")
                    bordered: true
                    enabled: !actProc.running
                    foreground: Commons.Color.popups.text
                    onClicked: {
                      root.act(storageRow.managed ? ["open", storageRow.modelData.app] : ["show", storageRow.modelData.id])
                      root.close()
                    }
                  }
                }
              }
            }
          }

          Repeater {
            model: root.tab === "apps" ? root.appItems || [] : []
            ListRow {
              id: appRow
              required property var modelData
              readonly property string entryId: String(modelData.desktop).replace(/\.desktop$/, "")
              width: rows.width
              icon: root.appIcon(entryId, [])
              title: modelData.name || modelData.id
              value: root.formatSize(modelData.size)
              Button {
                text: strings.t("apps.uninstall")
                bordered: true
                enabled: !actProc.running
                foreground: Commons.Color.popups.text
                // pacman asks before it removes anything.
                onClicked: { root.act(["uninstall", appRow.modelData.id]); root.close() }
              }
            }
          }

          Repeater {
            model: root.tab === "startup" ? root.startupItems || [] : []
            ListRow {
              id: startupRow
              required property var modelData
              width: rows.width
              title: modelData.name
              hint: modelData.hint
              ToggleSwitch {
                checked: startupRow.modelData.on
                busy: actProc.running || loadProc.running
                foreground: Commons.Color.popups.text
                onToggled: root.act(["startup-set", startupRow.modelData.id, startupRow.modelData.on ? "off" : "on"])
              }
            }
          }

          Repeater {
            model: root.tab === "running" ? root.openItems : []
            ListRow {
              id: runningRow
              required property var modelData
              width: rows.width
              icon: root.appIcon(modelData.id, modelData.aliases)
              title: root.appName(modelData.id, modelData.aliases)
              hint: modelData.windows > 0 ? root.count("running.windows", modelData.windows) : strings.t("running.background")
              value: root.formatSize(modelData.size)
              Button {
                text: strings.t("running.close")
                bordered: true
                foreground: Commons.Color.popups.text
                onClicked: root.closeApp(runningRow.modelData.id)
              }
            }
          }
        }
      }

      Label {
        width: parent.width
        visible: text !== ""
        text: root.tab !== "clean" ? root.toolError
          : root.confirming
          ? strings.t(root.trashChosen ? "confirm.trash" : "confirm").arg(root.formatSize(root.chosenSize))
          : root.message
        color: root.confirming || root.failed || root.tab !== "clean" ? Commons.Color.urgent : Commons.Color.popups.text
        wrapMode: Text.WordWrap
      }

      PanelSeparator { visible: root.tab === "clean"; foreground: Commons.Color.popups.text }

      ListRow {
        visible: root.tab === "clean" && root.deepSize > 0
        width: parent.width
        title: strings.t("deep")
        hint: strings.t("deep.hint")
        Button {
          text: root.deep ? strings.t("deep.hide") : strings.t("deep.show").arg(root.formatSize(root.deepSize))
          bordered: true
          enabled: !root.working
          foreground: Commons.Color.popups.text
          onClicked: { root.deep = !root.deep; root.confirming = false }
        }
      }

      Item {
        visible: root.tab === "clean"
        width: parent.width
        height: remindButton.implicitHeight

        Label {
          anchors.left: parent.left
          anchors.right: remindButton.left
          anchors.verticalCenter: parent.verticalCenter
          text: strings.t("remind")
        }
        Button {
          id: remindButton
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.sm
          text: root.remindAt > 0 ? strings.t("size.gb").arg(Commons.I18n.formatNumber(root.remindAt, 0)) : strings.t("remind.off")
          bordered: true
          foreground: Commons.Color.popups.text
          onClicked: root.nextRemind()
        }
      }

      Row {
        anchors.right: parent.right
        spacing: Style.spacing.controlGap

        Button {
          text: strings.t(root.confirming ? "cancel" : "rescan")
          bordered: true
          enabled: !root.working
          opacity: enabled ? 1 : 0.4
          foreground: Commons.Color.popups.text
          onClicked: {
            if (root.tab !== "clean") { root.toolError = ""; root.load() }
            else if (root.confirming) { root.confirming = false }
            else { root.message = ""; root.failed = false; root.scan() }
          }
        }
        Button {
          visible: root.tab === "clean" && root.shown.length > 0
          text: cleanProc.running ? strings.t("cleaning")
            : root.confirming ? strings.t("delete")
            : strings.t("clean").arg(root.formatSize(root.chosenSize))
          bordered: true
          selected: root.confirming
          enabled: !root.working && root.chosen.length > 0
          opacity: enabled ? 1 : 0.4
          foreground: root.confirming ? Commons.Color.urgent : Commons.Color.popups.text
          onClicked: { if (root.confirming) root.clean(); else root.confirming = true }
        }
      }
    }
  }
}
