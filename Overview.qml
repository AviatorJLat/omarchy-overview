import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Full-screen overview of every window, plus a Command-Tab style app row.
// Titles and app names come from other programs, so every label is plain text.
Item {
  id: root

  property bool shown: false
  property string mode: "expose"
  property int selected: 0
  property var entries: []
  property var sections: []
  // Expose groups keyed by monitor connector, so each screen draws only its own.
  property var sectionsByMonitor: ({})
  property var recent: []

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function clip(value, max) {
    var text = String(value || "").replace(/[\r\n\t]+/g, " ").trim()
    if (text.length <= max) return text
    return text.slice(0, max - 1) + "…"
  }

  function classOf(toplevel) {
    var ipc = toplevel.lastIpcObject || {}
    return String(ipc["class"] || ipc.initialClass || "")
  }

  // The panel's own model, from the EDID Hyprland already read.
  // A trailing serial is dropped when only the description string is available.
  function monitorModel(monitor) {
    var ipc = monitor.lastIpcObject || {}
    var model = String(ipc.model || "").trim()
    if (model) return model
    var description = String(monitor.description || "").trim()
    if (!description) return ""
    var parts = description.split(/\s+/)
    var last = parts[parts.length - 1]
    if (parts.length > 1 && /[0-9]/.test(last) && /^[A-Za-z0-9]+$/.test(last)) parts.pop()
    return parts.join(" ")
  }

  // Identical models (two of the same panel) keep the connector so they can be told apart.
  function monitorLabel(monitor) {
    if (!monitor) return ""
    var connector = String(monitor.name || "")
    var model = monitorModel(monitor)
    if (!model) return connector
    var monitors = Hyprland.monitors.values
    var same = 0
    for (var i = 0; i < monitors.length; i++) {
      if (monitorModel(monitors[i]) === model) same++
    }
    if (same > 1 && connector) return model + " " + connector
    return model
  }

  function workspaceLabel(workspace) {
    if (!workspace) return ""
    var name = String(workspace.name || "")
    if (name.indexOf("special:") === 0) return name.slice("special:".length)
    var id = workspace.id
    if (!(id > 0)) return name
    var slot = (id - 1) % 10 + 1
    return slot === 10 ? "0" : String(slot)
  }

  function iconFor(className) {
    var entry = className ? DesktopEntries.heuristicLookup(className) : null
    var icon = entry && entry.icon ? entry.icon : ""
    if (icon) {
      var path = Quickshell.iconPath(icon, true)
      if (path && path.length > 0) return path
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function appName(className, title) {
    var entry = className ? DesktopEntries.heuristicLookup(className) : null
    if (entry && entry.name) return clip(entry.name, 48)
    return clip(className || title, 48)
  }

  function noteRecent(address) {
    if (!address) return
    var next = [address]
    for (var i = 0; i < recent.length; i++) {
      if (recent[i] !== address) next.push(recent[i])
    }
    if (next.length > 80) next.length = 80
    recent = next
  }

  function rank(address) {
    var index = recent.indexOf(address)
    return index < 0 ? 1000 : index
  }

  function windowRecord(toplevel) {
    var className = classOf(toplevel)
    var title = clip(toplevel.title, 80)
    var workspace = toplevel.workspace
    var monitor = toplevel.monitor
    return {
      address: String(toplevel.address || ""),
      title: title,
      className: className,
      app: appName(className, title),
      icon: iconFor(className),
      monitor: monitorLabel(monitor),
      monitorName: monitor ? String(monitor.name || "") : "",
      monitorX: monitor ? monitor.x : 0,
      monitorY: monitor ? monitor.y : 0,
      workspaceId: workspace ? workspace.id : 0,
      workspace: workspaceLabel(workspace),
      where: strings.t("section").arg(monitorLabel(monitor)).arg(workspaceLabel(workspace))
    }
  }

  function rebuild() {
    var toplevels = Hyprland.toplevels.values
    var windows = []
    for (var i = 0; i < toplevels.length; i++) {
      var record = windowRecord(toplevels[i])
      if (record.address) windows.push(record)
    }

    if (mode === "switcher") {
      var byApp = {}
      var apps = []
      for (var w = 0; w < windows.length; w++) {
        var key = windows[w].className || windows[w].title || windows[w].address
        var existing = byApp[key]
        if (!existing || rank(windows[w].address) < rank(existing.address)) byApp[key] = windows[w]
      }
      for (var name in byApp) apps.push(byApp[name])
      apps.sort(function(a, b) { return rank(a.address) - rank(b.address) })
      entries = apps
      sections = []
      sectionsByMonitor = ({})
      return
    }

    windows.sort(function(a, b) {
      if (a.monitorY !== b.monitorY) return a.monitorY - b.monitorY
      if (a.monitorX !== b.monitorX) return a.monitorX - b.monitorX
      if (a.workspaceId !== b.workspaceId) return a.workspaceId - b.workspaceId
      return a.title < b.title ? -1 : (a.title > b.title ? 1 : 0)
    })
    var byMonitor = {}
    var order = []
    for (var n = 0; n < windows.length; n++) {
      var key = windows[n].monitorName || ""
      if (!byMonitor[key]) {
        byMonitor[key] = []
        order.push(key)
      }
      byMonitor[key].push(windows[n])
    }
    var grouped = {}
    for (var m = 0; m < order.length; m++) {
      var list = byMonitor[order[m]]
      var sectionsFor = []
      var current = null
      for (var w = 0; w < list.length; w++) {
        var heading = list[w].workspace || ""
        if (!current || current.heading !== heading) {
          current = { heading: heading, windows: [] }
          sectionsFor.push(current)
        }
        current.windows.push(list[w])
      }
      grouped[order[m]] = sectionsFor
    }
    sectionsByMonitor = grouped
    sections = []
    entries = windows
  }

  function activateEntry(entry) {
    shown = false
    if (!entry || !entry.address) return
    var address = String(entry.address).trim()
    if (address.indexOf("0x") !== 0) address = "0x" + address
    // Omarchy's dispatcher compiles the string as Lua. The keyword form is
    // not valid Lua, which is why "focuswindow address:…" failed to parse.
    Qt.callLater(function() {
      Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + address + "\" })")
    })
  }

  function showMode(nextMode) {
    mode = nextMode
    rebuild()
    selected = 0
    shown = true
  }

  function cycle(step) {
    var opening = !shown || mode !== "switcher"
    mode = "switcher"
    rebuild()
    if (entries.length === 0) {
      shown = true
      selected = 0
      return
    }
    if (opening) {
      selected = entries.length > 1 ? (step < 0 ? entries.length - 1 : 1) : 0
    } else {
      selected = (selected + step + entries.length) % entries.length
    }
    shown = true
  }

  function activate() {
    activateEntry(entries[selected])
  }

  function move(step) {
    if (entries.length === 0) return
    selected = (selected + step + entries.length) % entries.length
  }

  // Keep the highlighted app in view when the row is wider than the screen.
  function revealSelectedCard() {
    if (!shown || mode !== "switcher" || !switchFlick.visible) return
    var card = switchRepeater.itemAt(selected)
    if (!card) return
    var left = card.x
    var right = left + card.width
    if (left < switchFlick.contentX) switchFlick.contentX = left
    else if (right > switchFlick.contentX + switchFlick.width)
      switchFlick.contentX = right - switchFlick.width
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() {
      var top = Hyprland.activeToplevel
      if (top) root.noteRecent(top.address)
    }
  }

  ShellIpc {
    target: "jlat.overview"

    function expose(): void { root.showMode("expose") }
    function cycle(): void { root.cycle(1) }
    function cycleBack(): void { root.cycle(-1) }
    function close(): void { root.shown = false }
  }

  OverlayWindow {
    id: overlay
    shown: root.shown && root.mode === "switcher"

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: root.shown

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          root.shown = false
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          root.activate()
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
          root.move(-1)
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
          root.move(event.modifiers & Qt.ShiftModifier ? -1 : 1)
        } else {
          return
        }
        event.accepted = true
      }

      Rectangle {
        anchors.fill: parent
        color: Commons.Color.background
        opacity: 0.72
      }

      // Behind the cards. A click on a card is handled by that card; a click
      // anywhere else, including the gaps between cards, closes the view.
      // The old full-screen scroller sat on top of this and ate the click.
      MouseArea {
        anchors.fill: parent
        onClicked: root.shown = false
      }

      Column {
        id: switchCluster
        visible: root.mode === "switcher"
        anchors.centerIn: parent
        spacing: Style.spacing.md
        width: Math.min(
          Math.max(switchTitle.implicitWidth, switchHint.implicitWidth, switchRow.implicitWidth),
          keyCatcher.width - Style.spacing.panelPadding * 2
        )

        Text {
          id: switchTitle
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: strings.t("switcher.title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          visible: root.entries.length === 0
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: strings.t("empty")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Flickable {
          id: switchFlick
          visible: root.entries.length > 0
          width: parent.width
          height: switchRow.implicitHeight
          contentWidth: Math.max(switchRow.implicitWidth, width)
          contentHeight: height
          clip: true
          interactive: false
          boundsBehavior: Flickable.StopAtBounds

          Row {
            id: switchRow
            spacing: Style.spacing.md
            x: Math.max(0, (switchFlick.width - implicitWidth) / 2)

            Repeater {
              id: switchRepeater
              model: root.mode === "switcher" ? root.entries : []
              delegate: WindowCard {
                required property var modelData
                required property int index
                record: modelData
                chosen: root.selected === index
                wide: true
                onClicked: {
                  root.selected = index
                  root.activate()
                }
              }
            }
          }
        }

        Text {
          id: switchHint
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: strings.t("hint.switcher")
          color: Commons.Color.popups.text
          opacity: 0.7
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

    }
  }

  // One centered picker per screen. Each one lists only the windows on that screen.
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: exposeWindow
      required property var modelData
      readonly property bool keys: {
        var monitor = Hyprland.focusedMonitor
        return !!(monitor && String(monitor.name || "") === String(modelData.name || ""))
      }

      screen: modelData
      visible: root.shown && root.mode === "expose"
      // The window's own color is what the layer commits. A transparent window
      // with only anchored children was mapping a full-screen surface that
      // never painted, so the dim lives here and the cards sit on top of it.
      color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.72)
      anchors { top: true; left: true; bottom: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: keys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      WlrLayershell.namespace: "omarchy-overview"

      ExposePane {
        anchors.fill: parent
        monitorName: String(exposeWindow.modelData.name || "")
        keys: exposeWindow.keys
      }
    }
  }

  onSelectedChanged: if (shown && mode === "switcher") Qt.callLater(revealSelectedCard)
  onShownChanged: if (shown && mode === "switcher") Qt.callLater(function() {
    keyCatcher.forceActiveFocus()
    root.revealSelectedCard()
  })

  component ExposePane: Item {
    id: pane

    property string monitorName: ""
    property bool keys: false
    property int picked: 0

    readonly property var groups: {
      var all = root.sectionsByMonitor
      if (!all) return []
      return all[monitorName] || []
    }
    readonly property var cards: {
      var list = []
      var groups = pane.groups
      for (var i = 0; i < groups.length; i++) {
        var wins = groups[i].windows || []
        for (var j = 0; j < wins.length; j++) list.push(wins[j])
      }
      return list
    }
    readonly property real rowWidth: {
      var card = Style.space(150)
      var gap = Style.spacing.md
      var widest = 0
      var groups = pane.groups
      for (var i = 0; i < groups.length; i++) {
        var count = (groups[i].windows || []).length
        if (count < 1) continue
        var row = count * card + (count - 1) * gap
        if (row > widest) widest = row
      }
      return widest
    }

    function move(step) {
      if (cards.length === 0) return
      picked = (picked + step + cards.length) % cards.length
    }

    function activatePicked() {
      if (cards.length === 0) {
        root.shown = false
        return
      }
      var index = Math.max(0, Math.min(picked, cards.length - 1))
      root.activateEntry(cards[index])
    }

    onKeysChanged: if (keys && root.shown && root.mode === "expose") Qt.callLater(function() { paneKey.forceActiveFocus() })
    Connections {
      target: root
      function onShownChanged() {
        if (root.shown && root.mode === "expose") pane.picked = 0
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.shown = false
    }

    Item {
      id: paneKey
      anchors.fill: parent
      focus: pane.keys && root.shown && root.mode === "expose"

      Keys.onPressed: function(event) {
        if (!pane.keys) return
        if (event.key === Qt.Key_Escape) {
          root.shown = false
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          pane.activatePicked()
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
          pane.move(-1)
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
          pane.move(event.modifiers & Qt.ShiftModifier ? -1 : 1)
        } else {
          return
        }
        event.accepted = true
      }
    }

    Column {
      id: cluster
      anchors.centerIn: parent
      spacing: Style.spacing.md
      readonly property real limit: Math.max(
        Style.space(80),
        pane.height - exposeTitle.implicitHeight - exposeHint.implicitHeight - Style.spacing.panelPadding * 2 - spacing * 2
      )
      width: Math.min(
        Math.max(exposeTitle.implicitWidth, exposeHint.implicitWidth, pane.rowWidth),
        pane.width - Style.spacing.panelPadding * 2
      )

      Text {
        id: exposeTitle
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: strings.t("expose.title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        visible: pane.cards.length === 0
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: strings.t("empty")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Flickable {
        id: exposeFlick
        visible: pane.cards.length > 0
        width: parent.width
        height: Math.min(exposeColumn.implicitHeight, cluster.limit)
        contentWidth: width
        contentHeight: exposeColumn.implicitHeight
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds

        WheelHandler {
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          target: null
          onWheel: function(event) {
            var delta = event.pixelDelta.y || event.angleDelta.y / 8
            if (delta === 0) {
              event.accepted = false
              return
            }
            var bottom = Math.max(0, exposeFlick.contentHeight - exposeFlick.height)
            var next = Math.max(0, Math.min(bottom, exposeFlick.contentY - delta))
            if (next !== exposeFlick.contentY) exposeFlick.contentY = next
            event.accepted = true
          }
        }

        Column {
          id: exposeColumn
          width: exposeFlick.width
          spacing: Style.spacing.lg

          Repeater {
            model: pane.groups
            delegate: Column {
              required property var modelData
              width: exposeColumn.width
              spacing: Style.spacing.sm

              Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: modelData.heading
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
              }

              Flickable {
                id: sectionFlick
                width: parent.width
                height: sectionRow.implicitHeight
                contentWidth: Math.max(sectionRow.implicitWidth, width)
                contentHeight: height
                clip: true
                interactive: sectionRow.implicitWidth > width
                boundsBehavior: Flickable.StopAtBounds

                MouseArea {
                  width: Math.max(sectionRow.implicitWidth, sectionFlick.width)
                  height: sectionFlick.height
                  onClicked: root.shown = false
                }

                Row {
                  id: sectionRow
                  spacing: Style.spacing.md
                  x: Math.max(0, (sectionFlick.width - implicitWidth) / 2)

                  Repeater {
                    model: modelData.windows
                    delegate: WindowCard {
                      required property var modelData
                      record: modelData
                      chosen: pane.cards.length > pane.picked && pane.cards[pane.picked]
                        && pane.cards[pane.picked].address === modelData.address
                      onClicked: root.activateEntry(modelData)
                    }
                  }
                }
              }
            }
          }
        }
      }

      Text {
        id: exposeHint
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: strings.t("hint.expose")
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }
  }

  component WindowCard: Rectangle {
    id: card
    property var record
    property bool chosen: false
    property bool wide: false
    signal clicked()

    width: wide ? Style.space(120) : Style.space(150)
    height: wide ? Style.space(88) : Style.space(64)
    radius: Style.spacing.sm
    color: Commons.Color.popups.background
    border.width: chosen ? 2 : 1
    border.color: chosen ? Commons.Color.accent : Commons.Color.popups.border

    Row {
      anchors.fill: parent
      anchors.margins: Style.spacing.sm
      spacing: Style.spacing.sm

      Image {
        width: Style.space(22)
        height: Style.space(22)
        anchors.verticalCenter: parent.verticalCenter
        source: card.record ? card.record.icon : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
      }

      Column {
        width: parent.width - Style.space(28)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.xxs

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: card.record ? card.record.app : ""
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: card.record ? card.record.title : ""
          color: Commons.Color.popups.text
          opacity: 0.75
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
        Text {
          visible: !card.wide
          width: parent.width
          textFormat: Text.PlainText
          text: card.record ? card.record.where : ""
          color: Commons.Color.popups.text
          opacity: 0.55
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: card.clicked()
    }
  }
}
