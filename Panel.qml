import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A "This PC" view of your drives for the Omarchy bar. The bar icon opens a
// panel with one row per mounted drive: an icon for the kind of drive, a bar
// filled left to right with the space in use, and the space used and free.
// Click a drive (or pick it with the arrow keys and press Enter) to open it
// in your file manager.
//
// Drives come from the bundled disks.sh, which only runs findmnt and lsblk.
// It runs when the panel opens, every 10s while it is open, and once a minute
// otherwise so the bar icon can warn when a drive is nearly full.
//
// While the panel is open, io.sh reads each drive's read/write counters from
// /sys every few seconds (3 by default), and each row shows how fast the drive
// is reading and writing right now, with a drive light on its icon. Activity
// is always a speed (MB/s), never a percent, so it can't be mistaken for how
// full the drive is ("62% full").
Panel {
  id: root
  moduleName: "nekolegends.disks"
  ipcTarget: "nekolegends.disks"
  manageIpc: false

  // ---------- Settings (shell.json bar entry) ----------
  readonly property bool showLabel: setting("showLabel", false) === true
  readonly property var hidden: {
    var h = setting("hidden", ["/boot", "/efi"])
    return Array.isArray(h) ? h : []
  }
  readonly property real warnAt: clampSetting("warnAt", 0.75)
  readonly property real criticalAt: Math.max(warnAt, clampSetting("criticalAt", 0.9))
  readonly property bool alertInBar: setting("alertInBar", true) !== false
  readonly property string fileManager: {
    var f = setting("fileManager", "")
    return typeof f === "string" ? f.trim() : ""
  }

  readonly property int activityInterval: {
    var v = Number(setting("activityInterval", 3))
    return isFinite(v) && v >= 1 && v <= 60 ? Math.round(v * 1000) : 3000
  }

  readonly property string ioScriptPath: decodeURIComponent(String(Qt.resolvedUrl("io.sh")).replace(/^file:\/\//, ""))
  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("disks.sh")).replace(/^file:\/\//, ""))
  readonly property string colorsPath: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"

  property var allDisks: []
  property bool loaded: false
  readonly property var disks: Model.visible(allDisks, hidden)
  readonly property var totals: Model.totals(disks)
  readonly property var rootDisk: {
    for (var i = 0; i < disks.length; i++) if (disks[i].mount === "/") return disks[i]
    return disks.length ? disks[0] : null
  }
  readonly property int criticalCount: {
    var n = 0
    for (var i = 0; i < disks.length; i++) if (Math.round(Model.fraction(disks[i]) * 100) / 100 >= criticalAt) n++
    return n
  }

  // Theme colors: blue fill like Windows Explorer, yellow when getting full,
  // red when nearly full. Read from the theme's palette, with fallbacks for
  // themes that do not name these colors.
  property string themeToml: ""
  readonly property color okColor: Model.themeColor(themeToml, "blue") || Commons.Color.accent
  readonly property color warnColor: Model.themeColor(themeToml, "yellow") || "#e0af68"
  readonly property color criticalColor: Model.themeColor(themeToml, "red") || Commons.Color.urgent

  readonly property color activityColor: Model.themeColor(themeToml, "green") || "#9ece6a"

  // Activity: the last counter snapshot and the rates worked out from it.
  // Below ACTIVE_BYTES per second a drive counts as idle (journal trickle).
  readonly property real activeBytes: 4096
  property var ioPrev: null
  property real ioPrevTime: 0
  property var ioRates: ({})
  property bool ioReady: false

  // Keyboard cursor, shared with mouse hover so only one row lights up.
  property int selectedIndex: 0
  property bool cursorActive: false

  readonly property real openPanelIndicatorWidth: showLabel && !button.vertical ? button.glyphPaintedWidth : 0

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function clampSetting(name, fallback) {
    var v = Number(setting(name, fallback))
    return isFinite(v) && v > 0 && v <= 1 ? v : fallback
  }

  function size(n) {
    var b = Model.bytes(n)
    return Commons.I18n.formatNumber(b.value, b.decimals) + " " + b.unit
  }

  function pct(f) { return Commons.I18n.formatNumber(Math.round(f * 100)) + "%" }

  // Judge the color on the percent the row shows, so "90%" is never yellow.
  function levelColor(f) {
    var l = Model.level(Math.round(f * 100) / 100, warnAt, criticalAt)
    return l === "critical" ? criticalColor : (l === "warn" ? warnColor : okColor)
  }

  function displayName(d) { return Model.name(d) || strings.t("system") }

  function kindIcon(kind) {
    switch (kind) {
    case "nvme": return "󰢮"
    case "usb": return "󰕓"
    case "sd": return "󰑹"
    case "network": return "󰒍"
    default: return "󰋊"
    }
  }

  function kindText(kind) { return strings.t("kind." + kind) }

  function sample() { if (!proc.running) proc.running = true }

  function sampleIo() {
    if (ioProc.running) return
    var names = Model.knames(disks)
    if (names.length === 0) return
    ioProc.command = ["bash", root.ioScriptPath].concat(names)
    ioProc.running = true
  }

  function updateIo(text) {
    var now = Date.now()
    var next = Model.parseIo(text)
    if (ioPrev) {
      ioRates = Model.rates(ioPrev, next, now - ioPrevTime)
      ioReady = true
    }
    ioPrev = next
    ioPrevTime = now
  }

  function resetIo() {
    ioPrev = null
    ioPrevTime = 0
    ioRates = ({})
    ioReady = false
  }

  function rateOf(d) { return d && d.kname ? (ioRates[d.kname] || null) : null }
  function isActive(r) { return !!r && r.read + r.write >= activeBytes }
  function speed(n) { return strings.t("speed").arg(size(n)) }

  function activityText(d) {
    if (!ioReady) return strings.t("activity.measuring")
    var r = rateOf(d)
    if (!r) return strings.t("activity.unavailable")
    if (!isActive(r)) return strings.t("activity.idle")
    return strings.t("activity.rates").arg(speed(r.read)).arg(speed(r.write))
  }

  function update(text) {
    allDisks = Model.parse(text)
    loaded = true
    if (opened && !ioPrev) sampleIo()
    if (selectedIndex > disks.length - 1) selectedIndex = Math.max(0, disks.length - 1)
  }

  // Opens the drive in the file manager. The path is passed as its own argv
  // entry, never through a shell, so odd mount names stay literal.
  function openDisk(d) {
    if (!d) return
    var argv = root.fileManager !== "" ? [root.fileManager, d.mount] : ["xdg-open", d.mount]
    Commons.Util.execArgv(argv)
    root.close()
  }

  function moveCursor(dy) {
    if (disks.length === 0) return
    if (!cursorActive) { cursorActive = true; return }
    selectedIndex = Math.max(0, Math.min(disks.length - 1, selectedIndex + dy))
    var row = rows.itemAt(selectedIndex)
    if (row) flick.ensureVisible(row)
  }

  function toggleLabel() {
    root.settings = Object.assign({}, root.settings, { showLabel: !root.showLabel })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  ShellIpc {
    target: "nekolegends.disks"
    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function toggleLabel() { root.toggleLabel() }
    function refresh() { root.sample() }
  }

  onOpenedChanged: {
    if (opened) {
      cursorActive = false
      selectedIndex = 0
      colorsFile.reload()
      sample()
      // Counters from the last time the panel was open would average the
      // whole gap; start fresh and take a quick second reading.
      resetIo()
      sampleIo()
      ioWarmup.restart()
    }
  }
  Component.onCompleted: sample()

  Connections {
    target: Commons.Color
    function onAccentChanged() { colorsFile.reload() }
    function onForegroundChanged() { colorsFile.reload() }
  }

  FileView {
    id: colorsFile
    path: root.colorsPath
    blockLoading: false
    printErrors: false
    onLoaded: root.themeToml = String(text()).slice(0, 65536)
    onLoadFailed: root.themeToml = ""
  }

  Process {
    id: proc
    command: ["bash", root.scriptPath]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.update(text) }
  }

  Process {
    id: ioProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateIo(text) }
  }

  // First rates one second after opening, then every activityInterval.
  Timer {
    id: ioWarmup
    interval: 1000
    onTriggered: root.sampleIo()
  }

  Timer {
    interval: root.activityInterval
    running: root.opened
    repeat: true
    onTriggered: root.sampleIo()
  }

  Timer {
    interval: root.opened ? 10000 : 60000
    running: true
    repeat: true
    onTriggered: root.sample()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰋊"
    active: root.alertInBar && root.criticalCount > 0
    activeColor: root.criticalColor
    labelText: root.showLabel && !vertical && root.rootDisk ? root.size(root.rootDisk.avail) : ""
    slotSize: Style.bar.iconSlot * (root.showLabel && !vertical ? 2.6 : 1)
    tooltipText: {
      if (root.opened || !root.loaded) return ""
      var t = strings.t("tooltip").arg(root.size(root.totals.avail)).arg(root.size(root.totals.size))
      if (root.criticalCount > 0) t += "\n" + strings.tn("nearlyFull", root.criticalCount).arg(Commons.I18n.formatNumber(root.criticalCount))
      return t
    }
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleLabel()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: {
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.openDisk(root.disks[root.selectedIndex])
      }
      onTextKey: function(t) { if (t === "r") root.sample() }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        function ensureVisible(item) {
          var p = item.mapToItem(column, 0, 0)
          if (p.y < contentY) contentY = p.y
          else if (p.y + item.height > contentY + height) contentY = p.y + item.height - height
        }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(10)

          PanelHero {
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            iconComponent: Component {
              PlainText { text: "󰋊"; font.pixelSize: Style.font.display }
            }
            title: strings.t("title")
            meta: root.loaded
              ? strings.tn("drives", root.disks.length).arg(Commons.I18n.formatNumber(root.disks.length)).toUpperCase()
              : ""
            detail: root.loaded && root.disks.length
              ? strings.t("totalFree").arg(root.size(root.totals.avail)).arg(root.size(root.totals.size))
              : ""
          }

          PanelSeparator { foreground: root.bar.foreground }

          PlainText {
            visible: root.loaded && root.disks.length === 0
            width: parent.width
            text: strings.t("empty")
            opacity: 0.6
            wrapMode: Text.WordWrap
          }

          Repeater {
            id: rows
            model: root.disks
            delegate: DiskRow {}
          }
        }
      }
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    font.family: root.bar.fontFamily
  }

  // One drive: kind icon | name (mount) ... % full | usage bar |
  // used · free of total | drive light + read/write speed
  component DiskRow: CursorSurface {
    id: row
    required property var modelData
    required property int index
    readonly property var rate: root.rateOf(modelData)
    readonly property bool active: root.isActive(rate)
    readonly property real fraction: Model.fraction(modelData)
    readonly property color fillColor: root.levelColor(fraction)

    width: parent ? parent.width : 0
    implicitHeight: rowContent.implicitHeight + Style.space(16)
    hasCursor: root.cursorActive && root.selectedIndex === index
    foreground: root.bar.foreground
    fill: Style.hoverFillFor(root.bar.foreground, Commons.Color.accent)

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.selectedIndex = row.index
      }
      onClicked: root.openDisk(row.modelData)
    }

    // Fixed-width slot so every row's text starts at the same place,
    // whatever the width of its drive glyph.
    Item {
      id: icon
      width: Style.font.display * 1.4
      height: iconGlyph.implicitHeight
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter

      PlainText {
        id: iconGlyph
        anchors.centerIn: parent
        text: root.kindIcon(row.modelData.kind)
        color: Math.round(row.fraction * 100) / 100 >= root.criticalAt ? row.fillColor : root.bar.foreground
        font.pixelSize: Style.font.display
      }

      // Drive light: lit while the drive is reading or writing.
      Rectangle {
        visible: row.modelData.kname !== ""
        width: Style.space(7)
        height: width
        radius: width / 2
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        color: row.active ? root.activityColor : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.18)
        Behavior on color { ColorAnimation { duration: Style.duration(160) } }
      }
    }

    Column {
      id: rowContent
      anchors.left: icon.right
      anchors.leftMargin: Style.space(12)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(5)

      Item {
        width: parent.width
        implicitHeight: Math.max(nameText.implicitHeight, pctText.implicitHeight)

        PlainText {
          id: nameText
          anchors.left: parent.left
          anchors.right: pctText.left
          anchors.rightMargin: Style.space(8)
          text: root.displayName(row.modelData)
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight

          PlainText {
            // Mount point and drive kind, dimmed, right after the name.
            x: Math.min(nameText.implicitWidth, nameText.width) + Style.space(8)
            width: Math.max(0, nameText.width - x)
            anchors.baseline: parent.baseline
            text: row.modelData.mount + " · " + root.kindText(row.modelData.kind)
            opacity: 0.55
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }
        PlainText {
          id: pctText
          anchors.right: parent.right
          text: strings.t("percentFull").arg(root.pct(row.fraction))
          color: Math.round(row.fraction * 100) / 100 >= root.warnAt ? row.fillColor : root.bar.foreground
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }
      }

      // Usage bar: used space fills from the left, free space is the track.
      Item {
        width: parent.width
        implicitHeight: Style.space(10)

        Rectangle {
          id: track
          anchors.fill: parent
          radius: Style.space(3)
          color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.12)
          border.width: 1
          border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.18)
        }
        Rectangle {
          anchors.left: track.left
          anchors.top: track.top
          anchors.bottom: track.bottom
          radius: track.radius
          color: row.fillColor
          width: row.fraction > 0 ? Math.max(track.radius * 2, track.width * row.fraction) : 0
          Behavior on width { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
          Behavior on color { ColorAnimation { duration: Style.duration(200) } }
        }
      }

      Item {
        width: parent.width
        implicitHeight: usedText.implicitHeight

        PlainText {
          id: usedText
          anchors.left: parent.left
          text: strings.t("used").arg(root.size(row.modelData.used))
          opacity: 0.75
          font.pixelSize: Style.font.caption
        }
        PlainText {
          anchors.right: parent.right
          text: strings.t("freeOf").arg(root.size(row.modelData.avail)).arg(root.size(row.modelData.size))
          opacity: 0.75
          font.pixelSize: Style.font.caption
        }
      }

      // Activity: a speed, on its own line, so it reads differently from the
      // space numbers above.
      Item {
        visible: row.modelData.kname !== ""
        width: parent.width
        implicitHeight: activityLabel.implicitHeight

        PlainText {
          id: activityLabel
          anchors.left: parent.left
          text: strings.t("activity")
          opacity: 0.5
          font.pixelSize: Style.font.caption
        }
        PlainText {
          anchors.left: activityLabel.right
          anchors.leftMargin: Style.space(8)
          anchors.right: parent.right
          text: root.activityText(row.modelData)
          color: row.active ? root.activityColor : root.bar.foreground
          opacity: row.active ? 1 : 0.5
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }
  }
}
