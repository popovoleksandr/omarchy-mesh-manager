import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: mesh
  moduleName: "omarchy-mesh-manager"
  ipcTarget: "omarchy-mesh-manager"
  manageIpc: false

  readonly property Item panelFlick: panel.loadedContent ? panel.loadedContent.panelFlick : null

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int iconWidth: Math.round(Style.font.display * 1.2)

  property string expanded: ""    // the network whose settings are open
  property string confirming: ""  // the network about to be uninstalled
  property string copied: ""
  property bool adding: false     // choosing a network to install

  readonly property bool known: Model.NETWORKS.every(function(n) { return service.networks[n].known })
  readonly property var missing: Model.NETWORKS.filter(function(n) { return service.networks[n].known && !service.networks[n].installed })
  // With nothing installed there is only the choice to show.
  readonly property bool picking: missing.length > 0 && (adding || installedCount === 0)
  readonly property bool pickerOffered: missing.length > 0 && installedCount > 0
  onMissingChanged: if (missing.length === 0) adding = false
  property var inputs: ({ yggdrasil: "", mycelium: "" })
  property string inputProblem: ""

  // Everything the keyboard can reach, top to bottom, as "network:control".
  property string cursor: ""
  readonly property var targets: {
    var list = []
    if (mesh.pickerOffered) list.push("mesh:picker")
    if (mesh.picking) return list.concat(mesh.missing.map(function(network) { return network + ":install" }))
    Model.NETWORKS.forEach(function(network) {
      var info = service.networks[network]
      function add(name) { list.push(network + ":" + name) }
      if (!info.installed) return
      add("switch")
      if (info.address !== "") add("copy")
      if (info.state !== "stopped") add("restart")
      add("configure")
      if (mesh.expanded !== network) return
      add("boot")
      if (info.access === "denied") add("access")
      Model.rows(info.peers, service.drafts[network]).forEach(function(row, index) {
        if (row.configured) add("peer" + index)
      })
      add("input")
      add("add")
      if (Model.changes(service.drafts[network]) > 0) { add("save"); add("discard") }
      if (network === "yggdrasil") add("find")
      add("config")
      add("logs")
      if (mesh.confirming === network) { add("confirm"); add("cancel") }
      else add("uninstall")
    })
    return list
  }
  onTargetsChanged: if (cursor !== "" && targets.indexOf(cursor) === -1) cursor = ""

  readonly property int installedCount: Model.NETWORKS.filter(function(n) { return service.networks[n].installed }).length
  readonly property int runningCount: Model.NETWORKS.filter(function(n) { return service.networks[n].state === "running" }).length
  readonly property bool anyFailed: Model.NETWORKS.some(function(n) { return service.networks[n].state === "failed" })
  readonly property string summary: !known ? strings.t("state.checking")
    : installedCount === 0 ? strings.t("summary.none")
    : strings.t("summary").arg(Commons.I18n.formatNumber(runningCount)).arg(Commons.I18n.formatNumber(installedCount))

  function moveCursor(step) {
    if (targets.length === 0) return
    var index = targets.indexOf(cursor)
    cursor = targets[index === -1 ? 0 : Math.max(0, Math.min(targets.length - 1, index + step))]
  }

  function activate(target) {
    var network = target.split(":")[0]
    var control = target.split(":")[1]
    var info = service.networks[network]
    if (control === "picker") adding = !adding
    else if (control === "install") leaveFor(function() { service.install(network) })
    else if (control === "switch") info.state === "stopped" || info.state === "failed" ? service.start(network) : service.stop(network)
    else if (control === "copy") copyAddress(network)
    else if (control === "restart") service.restart(network)
    else if (control === "configure") toggleSettings(network)
    else if (control === "boot") service.setBoot(network, !info.boot)
    else if (control === "access") service.grantAccess()
    else if (control === "add") addPeer(network)
    else if (control === "save") service.savePeers(network)
    else if (control === "discard") service.setDraft(network, { add: [], remove: [] })
    else if (control === "find") leaveFor(function() { Quickshell.execDetached(["omarchy-launch-browser", "https://publicpeers.neilalexander.dev/"]) })
    else if (control === "config") leaveFor(function() { service.editConfig(network) })
    else if (control === "logs") leaveFor(function() { service.showLogs(network) })
    else if (control === "uninstall") confirming = network
    else if (control === "cancel") confirming = ""
    else if (control === "confirm") { confirming = ""; expanded = ""; leaveFor(function() { service.uninstall(network) }) }
    else if (control.indexOf("peer") === 0) {
      var row = Model.rows(info.peers, service.drafts[network])[Number(control.slice(4))]
      if (row && row.configured) service.setDraft(network, Model.togglePeer(service.drafts[network], row.uri))
    }
  }

  // A window opens, so get the panel out of its way.
  function leaveFor(action) {
    close()
    action()
  }

  function toggleSettings(network) {
    expanded = expanded === network ? "" : network
    confirming = ""
    inputProblem = ""
  }

  function copyAddress(network) {
    service.copy(service.networks[network].address)
    copied = network
    copiedTimer.restart()
  }

  function setInput(network, value) {
    var next = Object.assign({}, inputs)
    next[network] = value
    inputs = next
    inputProblem = ""
  }

  function addPeer(network) {
    var uri = String(inputs[network]).trim()
    if (uri === "") return
    var draft = service.drafts[network]
    inputProblem = Model.peerProblem(network, uri, service.networks[network].peers, draft)
    if (inputProblem !== "") return
    service.setDraft(network, Model.addPeer(draft, uri))
    setInput(network, "")
  }

  function stateText(network) {
    var info = service.networks[network]
    if (service.busyNetwork === network) {
      if (service.heading.running === true) return strings.t("state.starting")
      if (service.heading.running === false) return strings.t("state.stopping")
      return strings.t("state.working")
    }
    if (info.state === "running" && info.access === "ok" && info.peers.length > 0)
      return strings.tn("state.peers", info.peers.length)
        .arg(Commons.I18n.formatNumber(Model.connected(info.peers))).arg(Commons.I18n.formatNumber(info.peers.length))
    return strings.t("state." + info.state)
  }

  function peerText(row) {
    if (row.mark === "removed") return strings.t("peer.removed")
    if (!row.configured && row.state === "up") return strings.t("peer.found")
    if (row.state === "up" && row.latencyMs > 0)
      return strings.t("peer.latency").arg(Commons.I18n.formatNumber(row.latencyMs, row.latencyMs < 10 ? 1 : 0))
    return strings.t("peer." + row.state)
  }

  function scrollTo(item) {
    if (!panelFlick || !item) return
    Qt.callLater(function() {
      if (!item || !panelFlick) return
      var margin = Style.space(6)
      var top = item.mapToItem(panelFlick.contentItem, 0, 0).y
      var lowest = Math.max(0, panelFlick.contentHeight - panelFlick.height)
      if (top < panelFlick.contentY + margin) panelFlick.contentY = Math.max(0, top - margin)
      else if (top + item.height > panelFlick.contentY + panelFlick.height - margin)
        panelFlick.contentY = Math.min(lowest, top + item.height + margin - panelFlick.height)
    })
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: {
    if (!opened) { confirming = ""; adding = false; return }
    cursor = ""
    if (panelFlick) panelFlick.contentY = 0
    service.refresh()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Service {
    id: service
    strings: strings
    watching: mesh.opened
    refreshIntervalSec: Math.max(10, Math.min(3600, parseInt(mesh.setting("refreshIntervalSec", 60), 10) || 60))
  }

  Timer { id: copiedTimer; interval: 1600; onTriggered: mesh.copied = "" }

  ShellIpc {
    target: mesh.ipcTarget
    function open(): void { mesh.open() }
    function close(): void { mesh.close() }
    function show(): void { mesh.open() }
    function hide(): void { mesh.close() }
    function toggle(): void { mesh.toggle() }
    function settings(network: string): string {
      if (Model.NETWORKS.indexOf(network) === -1) return "unknown network"
      mesh.expanded = network
      mesh.open()
      return "ok"
    }
    function refresh(): string { service.refresh(); return "ok" }
    function status(): string {
      return Model.NETWORKS.map(function(n) { return n + ": " + service.networks[n].state }).join("\n")
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: mesh.bar
    text: "󱁉"
    active: mesh.anyFailed
    foreground: mesh.runningCount > 0 ? mesh.barForeground : Qt.darker(mesh.barForeground, 1.55)
    tooltipText: strings.t("title") + " · " + mesh.summary
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) service.refresh()
      else mesh.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: mesh
    bar: mesh.bar
    open: mesh.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(760))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias panelFlick: flick
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { mesh.moveCursor(dx + dy > 0 ? 1 : -1) }
      onActivateRequested: if (mesh.cursor !== "") {
        if (mesh.cursor.split(":")[1] === "input") mesh.inputWanted(mesh.cursor.split(":")[0])
        else mesh.activate(mesh.cursor)
      }
      onCloseRequested: mesh.close()
      onTabRequested: function(direction) { mesh.switchPanel(direction) }

      Connections {
        target: mesh
        function onInputLeft() { keyCatcher.forceActiveFocus() }
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(14)

          PanelHero {
            width: parent.width
            title: strings.t("title")
            meta: mesh.summary
            foreground: mesh.foreground
            fontFamily: mesh.fontFamily
            iconOpacity: mesh.runningCount > 0 ? 1 : 0.5
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                width: mesh.iconWidth
                horizontalAlignment: Text.AlignHCenter
                text: "󱁉"
                color: mesh.foreground
                font.family: mesh.fontFamily
                font.pixelSize: Style.font.display
              }
            }
            trailingControl: Component {
              HeroButton {
                id: addButton
                visible: mesh.pickerOffered
                hasCursor: mesh.cursor === "mesh:picker"
                onHasCursorChanged: if (hasCursor) mesh.scrollTo(addButton)
                fontFamily: mesh.fontFamily
                glyph: mesh.adding ? "󰅖" : "󰐕"
                tooltip: strings.t(mesh.adding ? "add.close" : "add")
                onClicked: mesh.activate("mesh:picker")
              }
            }
          }

          Picker { visible: mesh.picking }

          Repeater {
            model: Model.NETWORKS
            NetworkSection {
              required property string modelData
              network: modelData
              visible: info.installed && !mesh.picking
            }
          }
        }
      }
    }
  }

  signal inputWanted(string network)
  signal inputLeft()

  component Note: Text {
    textFormat: Text.PlainText
    width: parent ? parent.width : implicitWidth
    color: mesh.dim
    font.family: mesh.fontFamily
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.WordWrap
  }

  // A button that the keyboard cursor can land on.
  component Action: Button {
    property string target: ""
    bordered: true
    foreground: mesh.foreground
    fontFamily: mesh.fontFamily
    fontSize: Style.font.bodySmall
    iconSize: Style.font.body
    hasCursor: mesh.cursor === target
    onHasCursorChanged: if (hasCursor) mesh.scrollTo(this)
    onClicked: mesh.activate(target)
  }

  component NetworkIcon: Item {
    id: networkIcon
    property string network: ""
    property color color: mesh.foreground
    implicitWidth: mesh.iconWidth
    implicitHeight: Style.font.display

    YggdrasilIcon {
      anchors.centerIn: parent
      visible: networkIcon.network === "yggdrasil"
      iconSize: Style.font.display
      color: networkIcon.color
    }
    MyceliumIcon {
      anchors.centerIn: parent
      visible: networkIcon.network === "mycelium"
      iconSize: Style.font.display
      color: networkIcon.color
    }
  }

  // The networks that are not installed; choosing one installs it.
  component Picker: Column {
    width: parent ? parent.width : 0
    spacing: Style.space(10)

    PanelSeparator { foreground: mesh.foreground }
    PanelSectionHeader {
      text: strings.t("add").toUpperCase()
      foreground: mesh.foreground
      fontFamily: mesh.fontFamily
    }

    Repeater {
      model: mesh.missing

      CursorSurface {
        id: choice
        required property string modelData
        readonly property string target: modelData + ":install"

        width: parent.width
        implicitHeight: choiceRow.implicitHeight + Style.space(20)
        foreground: mesh.foreground
        bordered: true
        hasCursor: choiceMouse.containsMouse || mesh.cursor === target
        onHasCursorChanged: if (mesh.cursor === target) mesh.scrollTo(choice)

        RowLayout {
          id: choiceRow
          anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Style.space(10) }
          spacing: Style.space(12)

          NetworkIcon { network: choice.modelData }
          Column {
            Layout.fillWidth: true
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: service.labelOf(choice.modelData)
              color: mesh.foreground
              font.family: mesh.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }
            Note { text: strings.t("install." + choice.modelData) }
          }
          Text {
            textFormat: Text.PlainText
            text: "󰇚"
            color: mesh.dim
            font.family: mesh.fontFamily
            font.pixelSize: Style.font.heading
          }
        }
        MouseArea {
          id: choiceMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: mesh.activate(choice.target)
        }
      }
    }
  }

  component NetworkSection: Column {
    id: section

    property string network: ""

    readonly property var info: service.networks[network]
    readonly property var draft: service.drafts[network]
    readonly property bool busy: service.busyNetwork === network
    readonly property bool running: busy && service.heading.running !== undefined ? service.heading.running
      : info.state === "running" || info.state === "starting"
    readonly property bool open: mesh.expanded === network && info.installed
    readonly property color iconColor: info.state === "failed" ? mesh.urgent : (running ? mesh.foreground : mesh.dim)

    width: parent ? parent.width : 0
    spacing: Style.space(10)

    PanelSeparator { foreground: mesh.foreground }

    RowLayout {
      width: parent.width
      spacing: Style.heroTitleInset(mesh.iconWidth)

      NetworkIcon { network: section.network; color: section.iconColor }

      Column {
        Layout.fillWidth: true
        spacing: Style.space(2)

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: service.labelOf(section.network)
          color: mesh.foreground
          font.family: mesh.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          elide: Text.ElideRight
        }
        Note {
          text: mesh.stateText(section.network)
          color: section.info.state === "failed" && !section.busy ? mesh.urgent : mesh.dim
        }
      }

      ToggleSwitch {
        id: power
        Layout.rightMargin: -cursorPad
        checked: section.running
        busy: service.busy
        foreground: mesh.foreground
        hasCursor: mesh.cursor === section.network + ":switch"
        onHasCursorChanged: if (hasCursor) mesh.scrollTo(power)
        onToggled: mesh.activate(section.network + ":switch")

        PanelToolTip {
          visible: power.containsMouse
          text: strings.t(section.running ? "turnOff" : "turnOn")
          fontFamily: mesh.fontFamily
        }
      }
    }

    Note {
      visible: service.errorNetwork === section.network
      text: service.errorText
      color: mesh.urgent
    }

    // The address, copied with a click anywhere on it.
    CursorSurface {
      id: addressRow
      visible: section.info.address !== ""
      width: parent.width
      implicitHeight: address.implicitHeight + Style.space(12)
      foreground: mesh.foreground
      bordered: true
      hasCursor: addressMouse.containsMouse || mesh.cursor === section.network + ":copy"

      Text {
        id: address
        textFormat: Text.PlainText
        anchors { left: parent.left; right: copyGlyph.left; verticalCenter: parent.verticalCenter; margins: Style.space(10) }
        text: mesh.copied === section.network ? strings.t("copied") : section.info.address
        color: mesh.foreground
        font.family: mesh.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideMiddle
      }
      Text {
        id: copyGlyph
        textFormat: Text.PlainText
        anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: Style.space(10) }
        text: mesh.copied === section.network ? "󰄬" : "󰆏"
        color: mesh.dim
        font.family: mesh.fontFamily
        font.pixelSize: Style.font.body
      }
      MouseArea {
        id: addressMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: mesh.copyAddress(section.network)
        PanelToolTip { visible: addressMouse.containsMouse; text: strings.t("copyAddress"); fontFamily: mesh.fontFamily }
      }
    }

    Flow {
      width: parent.width
      spacing: Style.space(8)

      Action {
        visible: section.info.state !== "stopped"
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        target: section.network + ":restart"
        text: strings.t("restart")
        iconText: "󰜉"
      }
      Action {
        target: section.network + ":configure"
        text: strings.t(section.open ? "done" : "configure")
        iconText: section.open ? "󰅃" : "󰘮"
      }
    }

    Loader {
      active: section.open
      visible: active
      width: parent.width
      sourceComponent: Component { Settings { network: section.network } }
    }
  }

  component Settings: Column {
    id: settingsView

    required property string network
    readonly property var info: service.networks[network]
    readonly property var draft: service.drafts[network]
    readonly property bool alive: info.state === "running"

    spacing: Style.space(10)

    Item {
      width: parent.width
      implicitHeight: boot.implicitHeight

      Text {
        textFormat: Text.PlainText
        anchors { left: parent.left; right: boot.left; verticalCenter: parent.verticalCenter }
        text: strings.t("boot")
        color: mesh.foreground
        font.family: mesh.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }
      ToggleSwitch {
        id: boot
        anchors { right: parent.right; rightMargin: -cursorPad; verticalCenter: parent.verticalCenter }
        checked: service.busyNetwork === settingsView.network && service.heading.boot !== undefined
          ? service.heading.boot : settingsView.info.boot
        busy: service.busy
        foreground: mesh.foreground
        hasCursor: mesh.cursor === settingsView.network + ":boot"
        onHasCursorChanged: if (hasCursor) mesh.scrollTo(boot)
        onToggled: mesh.activate(settingsView.network + ":boot")
      }
    }

    PanelSectionHeader {
      text: strings.t("peers").toUpperCase()
      foreground: mesh.foreground
      fontFamily: mesh.fontFamily
    }

    Note {
      visible: text !== ""
      text: {
        if (settingsView.info.access === "denied") return strings.t("peers.denied")
        if (peerRows.count > 0) return ""
        if (!settingsView.alive && settingsView.network === "yggdrasil") return strings.t("peers.off")
        if (settingsView.alive && settingsView.info.access !== "ok") return strings.t("peers.unavailable")
        return strings.t("peers.none")
      }
    }
    Action {
      visible: settingsView.info.access === "denied"
      enabled: !service.busy
      target: settingsView.network + ":access"
      text: strings.t("peers.allow")
      iconText: "󰍀"
    }

    Column {
      visible: peerRows.count > 0
      width: parent.width
      spacing: Style.space(2)

      Repeater {
        id: peerRows
        model: Model.rows(settingsView.info.peers, settingsView.draft)

        CursorSurface {
          id: peerRow
          required property var modelData
          required property int index
          readonly property string target: settingsView.network + ":peer" + index

          width: parent.width
          implicitHeight: Math.max(uri.implicitHeight + Style.space(10), drop.implicitHeight)
          foreground: mesh.foreground
          hasCursor: mesh.cursor === target || rowHover.hovered
          onHasCursorChanged: if (mesh.cursor === target) mesh.scrollTo(peerRow)

          HoverHandler { id: rowHover }

          Rectangle {
            id: dot
            anchors { left: parent.left; leftMargin: Style.space(8); verticalCenter: parent.verticalCenter }
            width: Style.space(6)
            height: width
            radius: width / 2
            color: peerRow.modelData.state === "up" ? mesh.foreground : "transparent"
            border.width: 1
            border.color: peerRow.modelData.state === "up" ? mesh.foreground : mesh.dim
          }
          Text {
            id: uri
            textFormat: Text.PlainText
            anchors { left: dot.right; right: note.left; leftMargin: Style.space(10); rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
            text: peerRow.modelData.uri
            color: peerRow.modelData.mark === "removed" ? mesh.dim : mesh.foreground
            font.family: mesh.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.strikeout: peerRow.modelData.mark === "removed"
            elide: Text.ElideMiddle
          }
          Text {
            id: note
            textFormat: Text.PlainText
            anchors { right: drop.left; rightMargin: Style.space(4); verticalCenter: parent.verticalCenter }
            text: mesh.peerText(peerRow.modelData)
            color: mesh.dim
            font.family: mesh.fontFamily
            font.pixelSize: Style.font.caption
          }
          PanelActionButton {
            id: drop
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            enabled: peerRow.modelData.configured
            opacity: enabled ? 1 : 0
            iconText: peerRow.modelData.mark === "removed" ? "󰕌" : "󰅖"
            tooltipText: strings.t(peerRow.modelData.mark === "removed" ? "peer.undo" : "peer.remove")
            foreground: mesh.foreground
            fontFamily: mesh.fontFamily
            fontSize: Style.font.body
            onClicked: mesh.activate(peerRow.target)
          }
        }
      }
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      TextField {
        id: input
        Layout.fillWidth: true
        foreground: mesh.foreground
        font.pixelSize: Style.font.bodySmall
        maximumLength: 300
        placeholderText: settingsView.network === "mycelium" ? "tcp://192.0.2.1:9651" : "tls://example.org:443"
        text: mesh.inputs[settingsView.network]
        hasCursor: mesh.cursor === settingsView.network + ":input"
        onHasCursorChanged: if (hasCursor) mesh.scrollTo(input)
        onTextEdited: mesh.setInput(settingsView.network, text)
        onAccepted: mesh.addPeer(settingsView.network)
        // Keys the field leaves alone would otherwise move the panel's cursor.
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            mesh.inputLeft()
            if (event.key !== Qt.Key_Escape) mesh.moveCursor(event.key === Qt.Key_Down ? 1 : -1)
            event.accepted = true
          }
        }
        onActiveFocusChanged: if (activeFocus) mesh.cursor = settingsView.network + ":input"

        Connections {
          target: mesh
          function onInputWanted(network) { if (network === settingsView.network) input.forceActiveFocus() }
        }
      }
      Action {
        target: settingsView.network + ":add"
        text: strings.t("peer.add")
        iconText: "󰐕"
      }
    }

    Note {
      visible: mesh.inputProblem !== ""
      text: mesh.inputProblem === "" ? "" : strings.t(mesh.inputProblem)
      color: mesh.urgent
    }

    Flow {
      visible: Model.changes(settingsView.draft) > 0
      width: parent.width
      spacing: Style.space(8)

      Action {
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        active: true
        target: settingsView.network + ":save"
        text: strings.t(settingsView.info.state === "stopped" ? "save.stopped" : "save")
        iconText: "󰄬"
      }
      Action {
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        target: settingsView.network + ":discard"
        text: strings.t("discard")
        iconText: "󰕌"
      }
    }

    Flow {
      width: parent.width
      spacing: Style.space(8)

      Action {
        visible: settingsView.network === "yggdrasil"
        target: "yggdrasil:find"
        text: strings.t("peers.find")
        iconText: "󰏌"
      }
      Action { target: settingsView.network + ":config"; text: strings.t("config"); iconText: "󰷉" }
      Action { target: settingsView.network + ":logs"; text: strings.t("logs"); iconText: "󰧭" }
      Action {
        visible: mesh.confirming !== settingsView.network
        target: settingsView.network + ":uninstall"
        text: strings.t("uninstall")
        iconText: "󰩺"
      }
    }

    Note {
      visible: mesh.confirming === settingsView.network
      text: strings.t("uninstall.ask").arg(service.labelOf(settingsView.network))
      color: mesh.foreground
    }
    Flow {
      visible: mesh.confirming === settingsView.network
      width: parent.width
      spacing: Style.space(8)

      Action {
        target: settingsView.network + ":confirm"
        text: strings.t("uninstall")
        iconText: "󰩺"
        foreground: mesh.urgent
        accent: mesh.urgent
      }
      Action { target: settingsView.network + ":cancel"; text: strings.t("cancel") }
    }
  }
}
