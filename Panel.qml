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
  property string copied: ""      // the target that was just copied
  property bool adding: false     // choosing a network to install

  // In the open settings: the name typed for a profile, the profile it renames
  // if any, the one about to be deleted, and what is wrong.
  property string profileName: ""
  property string renaming: ""
  property string deleting: ""
  property string profileProblem: ""

  readonly property bool known: Model.NETWORKS.every(function(n) { return service.networks[n].known })
  readonly property var missing: Model.NETWORKS.filter(function(n) { return service.networks[n].known && !service.networks[n].installed })
  // With nothing installed there is only the choice to show.
  readonly property bool picking: missing.length > 0 && (adding || installedCount === 0)
  readonly property bool pickerOffered: missing.length > 0 && installedCount > 0
  onMissingChanged: if (missing.length === 0) adding = false
  onPickingChanged: if (picking && opened) service.lookUpFlaws()
  property var inputs: Model.each(function() { return "" })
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
      if (mesh.expanded !== network && info.profiles.length > 1) info.profiles.forEach(function(profile, index) { add("use" + index) })
      if (info.state !== "stopped") add("restart")
      add("configure")
      if (mesh.expanded !== network) return
      if (info.ready) add("boot")
      info.profiles.forEach(function(profile, index) {
        add("use" + index)
        add("rename" + index)
        if (!profile.active) add("delete" + index)
      })
      if (mesh.deleting !== "") { add("deleteConfirm"); add("deleteCancel") }
      add("profileName")
      if (mesh.renaming !== "") { add("profileRename"); add("profileCancel") }
      else if (mesh.profileName !== "") { add("profileCopy"); add("profileFresh"); add("profileCancel") }
      if (info.id !== "") add("copyId")
      if (Model.ABOUT[network].form) { add("name"); add("secret"); add("ipv4") }
      if (info.access === "denied") add("access")
      Model.rows(info.peers, service.drafts[network]).forEach(function(row, index) {
        if (row.configured) add("peer" + index)
      })
      if (mesh.canAdd(network)) { add("input"); add("add") }
      if (Model.changes(service.drafts[network]) > 0) { add("save"); add("discard") }
      if (Model.ABOUT[network].find) add("find")
      if (info.config !== "") add("config")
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

  // Controls the keyboard types into rather than presses.
  readonly property var fields: ["input", "name", "secret", "ipv4", "profileName"]

  // ZeroTier joins through its running daemon; the rest only edit a file.
  function canAdd(network) {
    return Model.ABOUT[network].list === "peers" || service.networks[network].state === "running"
  }

  function moveCursor(step) {
    if (targets.length === 0) return
    var index = targets.indexOf(cursor)
    cursor = targets[index === -1 ? 0 : Math.max(0, Math.min(targets.length - 1, index + step))]
  }

  function activate(target) {
    var network = target.split(":")[0]
    var control = target.split(":")[1]
    var info = service.networks[network]
    var numbered = control.match(/^(use|rename|delete)([0-9]+)$/)
    if (numbered) profileAction(network, numbered[1], info.profiles[Number(numbered[2])])
    else if (control.indexOf("profile") === 0) saveProfile(network, control)
    else if (control === "deleteConfirm") service.changeProfile(network, { do: "delete", id: deleting })
    else if (control === "deleteCancel") deleting = ""
    else if (control === "picker") adding = !adding
    else if (control === "install") leaveFor(function() { service.install(network) })
    else if (control === "switch") {
      if (!info.ready) { if (expanded !== network) toggleSettings(network) }
      else if (info.state === "stopped" || info.state === "failed") service.start(network)
      else service.stop(network)
    }
    else if (control === "copy") copy(target, info.address)
    else if (control === "copyId") copy(target, info.id)
    else if (control === "restart") service.restart(network)
    else if (control === "configure") toggleSettings(network)
    else if (control === "boot") service.setBoot(network, !info.boot)
    else if (control === "access") service.grantAccess(network)
    else if (control === "add") addPeer(network)
    else if (control === "save") {
      inputProblem = Model.draftProblem(info, service.drafts[network])
      if (inputProblem === "") service.saveChanges(network)
    }
    else if (control === "discard") { inputProblem = ""; service.setDraft(network, Model.noChanges()) }
    else if (control === "find") leaveFor(function() { Quickshell.execDetached(["omarchy-launch-browser", Model.ABOUT[network].find]) })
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
    leaveProfiles()
  }

  function leaveProfiles() {
    profileName = ""
    renaming = ""
    deleting = ""
    profileProblem = ""
  }

  function profileLabel(profile) { return profile.name || strings.t("profile.first") }

  function profileAction(network, action, profile) {
    if (!profile) return
    if (action === "use") {
      if (profile.active || blockedByDraft(network)) return
      service.changeProfile(network, { do: "use", id: profile.id })
    } else if (action === "rename") {
      leaveProfiles()
      renaming = profile.id
      profileName = profileLabel(profile)
      inputWanted(network + ":profileName")
    } else if (!profile.active) {
      leaveProfiles()
      deleting = profile.id
    }
  }

  // Unsaved changes were made for the profile in use, so it can't just change.
  function blockedByDraft(network) {
    if (Model.changes(service.drafts[network]) === 0) return false
    if (expanded === network) profileProblem = "profile.unsaved"
    else service.showError(network, strings.t("profile.unsaved"))
    return true
  }

  function saveProfile(network, control) {
    if (control === "profileCancel") { leaveProfiles(); return }
    profileProblem = Model.profileProblem(service.networks[network].profiles, profileName, strings.t("profile.first"), renaming)
    if (profileProblem !== "") return
    var name = profileName.trim()
    if (control === "profileRename") service.changeProfile(network, { do: "rename", id: renaming, name: name })
    // A copy has what is in force, so unsaved changes still fit on top of it.
    else if (control === "profileCopy") service.changeProfile(network, { do: "copy", name: name })
    else if (control === "profileFresh" && !blockedByDraft(network)) service.changeProfile(network, { do: "fresh", name: name })
  }

  function copy(target, value) {
    service.copy(value)
    copied = target
    copiedTimer.restart()
  }

  function setInput(network, value) {
    var next = Object.assign({}, inputs)
    next[network] = value
    inputs = next
    inputProblem = ""
  }

  function setField(network, field, value) {
    service.setDraft(network, Model.setField(service.drafts[network], service.networks[network], field, value))
    inputProblem = ""
  }

  function addPeer(network) {
    var typed = String(inputs[network]).trim()
    if (typed === "") return
    var draft = service.drafts[network]
    inputProblem = Model.peerProblem(network, typed, service.networks[network].peers, draft)
    if (inputProblem !== "") return
    service.setDraft(network, Model.addPeer(network, draft, typed))
    setInput(network, "")
  }

  function stateText(network) {
    var info = service.networks[network]
    if (service.busyNetwork === network) {
      if (service.heading.running === true) return strings.t("state.starting")
      if (service.heading.running === false) return strings.t("state.stopping")
      return strings.t("state.working")
    }
    if (!info.ready) return strings.t("state.unset")
    if (info.state === "running" && info.access === "ok" && Model.ABOUT[network].form) {
      var others = Model.machines(info.peers)
      return strings.tn("state.machines", others).arg(Commons.I18n.formatNumber(others))
    }
    if (info.state === "running" && info.access === "ok" && info.peers.length > 0)
      return strings.tn("state." + Model.ABOUT[network].list, info.peers.length)
        .arg(Commons.I18n.formatNumber(Model.connected(info.peers))).arg(Commons.I18n.formatNumber(info.peers.length))
    return strings.t("state." + info.state)
  }

  function peerText(row) {
    if (row.mark === "removed") return strings.t("peer.removed")
    if (row.state === "up" && row.note !== "") return row.note
    if (!row.configured && !row.node && row.state === "up") return strings.t("peer.found")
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
    if (!opened) { confirming = ""; deleting = ""; adding = false; return }
    cursor = ""
    if (panelFlick) panelFlick.contentY = 0
    service.refresh()
    if (picking) service.lookUpFlaws()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Service {
    id: service
    strings: strings
    watching: mesh.opened
    onChanged: function(network) { if (network === mesh.expanded) mesh.leaveProfiles() }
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
      if (mesh.expanded !== network) mesh.toggleSettings(network)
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
        if (mesh.fields.indexOf(mesh.cursor.split(":")[1]) !== -1) mesh.inputWanted(mesh.cursor)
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

  signal inputWanted(string target)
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
    CjdnsIcon {
      anchors.centerIn: parent
      visible: networkIcon.network === "cjdns"
      iconSize: Style.font.display
      color: networkIcon.color
    }
    FipsIcon {
      anchors.centerIn: parent
      visible: networkIcon.network === "fips"
      iconSize: Style.font.display
      color: networkIcon.color
    }
    EasyTierIcon {
      anchors.centerIn: parent
      visible: networkIcon.network === "easytier"
      iconSize: Style.font.display
      color: networkIcon.color
    }
    ZeroTierIcon {
      anchors.centerIn: parent
      visible: networkIcon.network === "zerotier"
      iconSize: Style.font.display
      color: networkIcon.color
    }
  }

  // A value that a click anywhere on it copies.
  component CopyRow: CursorSurface {
    id: copyRow
    property string target: ""
    property string value: ""
    property string tip: ""

    width: parent ? parent.width : 0
    implicitHeight: copyText.implicitHeight + Style.space(12)
    foreground: mesh.foreground
    bordered: true
    hasCursor: copyMouse.containsMouse || mesh.cursor === target
    onHasCursorChanged: if (mesh.cursor === target) mesh.scrollTo(copyRow)

    Text {
      id: copyText
      textFormat: Text.PlainText
      anchors { left: parent.left; right: copyGlyph.left; verticalCenter: parent.verticalCenter; margins: Style.space(10) }
      text: mesh.copied === copyRow.target ? strings.t("copied") : copyRow.value
      color: mesh.foreground
      font.family: mesh.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideMiddle
    }
    Text {
      id: copyGlyph
      textFormat: Text.PlainText
      anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: Style.space(10) }
      text: mesh.copied === copyRow.target ? "󰄬" : "󰆏"
      color: mesh.dim
      font.family: mesh.fontFamily
      font.pixelSize: Style.font.body
    }
    MouseArea {
      id: copyMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: mesh.activate(copyRow.target)
      PanelToolTip { visible: copyMouse.containsMouse; text: copyRow.tip; fontFamily: mesh.fontFamily }
    }
  }

  // A text field the keyboard cursor can land on.
  component Input: TextField {
    id: input
    property string target: ""
    foreground: mesh.foreground
    font.pixelSize: Style.font.bodySmall
    hasCursor: mesh.cursor === target
    onHasCursorChanged: if (hasCursor) mesh.scrollTo(input)
    // Keys the field leaves alone would otherwise move the panel's cursor.
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
        mesh.inputLeft()
        if (event.key !== Qt.Key_Escape) mesh.moveCursor(event.key === Qt.Key_Down ? 1 : -1)
        event.accepted = true
      }
    }
    onActiveFocusChanged: if (activeFocus) mesh.cursor = target

    Connections {
      target: mesh
      function onInputWanted(wanted) { if (wanted === input.target) input.forceActiveFocus() }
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
            Note {
              visible: service.flaws[choice.modelData] !== undefined
              text: visible ? strings.t("flaw.offered").arg(service.flaws[choice.modelData]) : ""
              color: mesh.urgent
            }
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

    Note {
      visible: section.info.flaw !== ""
      text: strings.t("flaw.installed").arg(section.info.flaw)
      color: mesh.urgent
    }

    CopyRow {
      visible: section.info.address !== ""
      target: section.network + ":copy"
      value: section.info.address
      tip: strings.t("copyAddress")
    }

    // Profiles to switch between; open settings list them instead.
    Flow {
      visible: section.info.profiles.length > 1 && !section.open
      width: parent.width
      spacing: Style.space(8)

      Repeater {
        model: section.info.profiles

        Action {
          required property var modelData
          required property int index
          readonly property bool inUse: section.busy && service.heading.profile !== undefined
            ? service.heading.profile === modelData.id : modelData.active
          enabled: !service.busy
          opacity: enabled || inUse ? 1 : 0.5
          active: inUse
          target: section.network + ":use" + index
          text: mesh.profileLabel(modelData)
          iconText: inUse ? "󰄬" : ""
        }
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
    readonly property var about: Model.ABOUT[network]

    spacing: Style.space(10)

    Item {
      visible: settingsView.info.ready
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

    ProfileList { network: settingsView.network }

    PanelSectionHeader {
      visible: settingsView.info.id !== ""
      text: visible ? strings.t("id." + settingsView.network).toUpperCase() : ""
      foreground: mesh.foreground
      fontFamily: mesh.fontFamily
    }
    CopyRow {
      visible: settingsView.info.id !== ""
      target: settingsView.network + ":copyId"
      value: settingsView.info.id
      tip: strings.t("copyId")
    }

    Loader {
      active: settingsView.about.form === true
      visible: active
      width: parent.width
      sourceComponent: Component { NetworkForm { network: settingsView.network } }
    }

    PanelSectionHeader {
      text: strings.t(settingsView.about.list).toUpperCase()
      foreground: mesh.foreground
      fontFamily: mesh.fontFamily
    }

    Note {
      visible: text !== ""
      text: {
        var list = settingsView.about.list, label = service.labelOf(settingsView.network)
        if (settingsView.info.access === "denied") return strings.t(list + ".denied").arg(label)
        if (peerRows.count > 0) return ""
        // Mycelium's peers are in its unit, so they show while it is stopped.
        if (!settingsView.alive && settingsView.info.ready && settingsView.network !== "mycelium") return strings.t(list + ".off").arg(label)
        if (settingsView.alive && settingsView.info.access !== "ok") return strings.t(list + ".unavailable")
        return strings.t("none." + settingsView.network)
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
            text: peerRow.modelData.label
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
      visible: mesh.canAdd(settingsView.network)
      width: parent.width
      spacing: Style.space(8)

      Input {
        target: settingsView.network + ":input"
        Layout.fillWidth: true
        maximumLength: 8000
        placeholderText: settingsView.about.example
        text: mesh.inputs[settingsView.network]
        onTextEdited: mesh.setInput(settingsView.network, text)
        onAccepted: mesh.addPeer(settingsView.network)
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
        text: strings.t(!settingsView.info.ready ? "save.start"
          : settingsView.about.restarts && settingsView.info.state !== "stopped" ? "save" : "save.stopped")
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
        visible: settingsView.about.find !== undefined
        target: settingsView.network + ":find"
        text: visible ? strings.t("find." + settingsView.network) : ""
        iconText: "󰏌"
      }
      Action {
        visible: settingsView.info.config !== ""
        target: settingsView.network + ":config"
        text: strings.t("config")
        iconText: "󰷉"
      }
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

  // Sets of this network's settings and key: switch, add, rename, delete.
  component ProfileList: Column {
    id: profileList

    required property string network
    readonly property var info: service.networks[network]
    readonly property bool typing: mesh.profileName !== "" || mesh.renaming !== ""

    width: parent ? parent.width : 0
    spacing: Style.space(10)

    PanelSectionHeader {
      text: strings.t("profiles").toUpperCase()
      foreground: mesh.foreground
      fontFamily: mesh.fontFamily
    }

    Column {
      width: parent.width
      spacing: Style.space(2)

      Repeater {
        model: profileList.info.profiles

        CursorSurface {
          id: profileRow
          required property var modelData
          required property int index
          readonly property bool inUse: service.busyNetwork === profileList.network && service.heading.profile !== undefined
            ? service.heading.profile === modelData.id : modelData.active
          readonly property string target: profileList.network + ":use" + index

          width: parent.width
          implicitHeight: Math.max(profileLabel.implicitHeight + Style.space(10), renameButton.implicitHeight)
          foreground: mesh.foreground
          hasCursor: mesh.cursor === target || profileHover.hovered
          onHasCursorChanged: if (mesh.cursor === target) mesh.scrollTo(profileRow)

          HoverHandler { id: profileHover }
          MouseArea {
            anchors.fill: parent
            enabled: !service.busy && !profileRow.modelData.active
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mesh.activate(profileRow.target)
          }

          Rectangle {
            id: profileDot
            anchors { left: parent.left; leftMargin: Style.space(8); verticalCenter: parent.verticalCenter }
            width: Style.space(6)
            height: width
            radius: width / 2
            color: profileRow.inUse ? mesh.foreground : "transparent"
            border.width: 1
            border.color: profileRow.inUse ? mesh.foreground : mesh.dim
          }
          Text {
            id: profileLabel
            textFormat: Text.PlainText
            anchors { left: profileDot.right; right: profileNote.left; leftMargin: Style.space(10); rightMargin: Style.space(8); verticalCenter: parent.verticalCenter }
            text: mesh.profileLabel(profileRow.modelData)
            color: mesh.foreground
            font.family: mesh.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
          Text {
            id: profileNote
            textFormat: Text.PlainText
            anchors { right: renameButton.left; rightMargin: Style.space(4); verticalCenter: parent.verticalCenter }
            text: profileRow.inUse ? strings.t("profile.active") : (profileRow.hasCursor ? strings.t("profile.use") : "")
            color: mesh.dim
            font.family: mesh.fontFamily
            font.pixelSize: Style.font.caption
          }
          PanelActionButton {
            id: renameButton
            anchors { right: deleteButton.left; verticalCenter: parent.verticalCenter }
            hasCursor: mesh.cursor === profileList.network + ":rename" + profileRow.index
            onHasCursorChanged: if (hasCursor) mesh.scrollTo(profileRow)
            iconText: "󰏫"
            tooltipText: strings.t("profile.rename")
            foreground: mesh.foreground
            fontFamily: mesh.fontFamily
            fontSize: Style.font.body
            onClicked: mesh.activate(profileList.network + ":rename" + profileRow.index)
          }
          PanelActionButton {
            id: deleteButton
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            hasCursor: mesh.cursor === profileList.network + ":delete" + profileRow.index
            onHasCursorChanged: if (hasCursor) mesh.scrollTo(profileRow)
            enabled: !profileRow.modelData.active
            opacity: enabled ? 1 : 0
            iconText: "󰩺"
            tooltipText: strings.t("profile.delete")
            foreground: mesh.foreground
            hoverColor: mesh.urgent
            fontFamily: mesh.fontFamily
            fontSize: Style.font.body
            onClicked: mesh.activate(profileList.network + ":delete" + profileRow.index)
          }
        }
      }
    }

    Note {
      visible: mesh.deleting !== ""
      text: {
        var going = profileList.info.profiles.filter(function(profile) { return profile.id === mesh.deleting })[0]
        return going ? strings.t("profile.delete.ask").arg(mesh.profileLabel(going)) : ""
      }
      color: mesh.foreground
    }
    Flow {
      visible: mesh.deleting !== ""
      width: parent.width
      spacing: Style.space(8)

      Action {
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        target: profileList.network + ":deleteConfirm"
        text: strings.t("profile.delete")
        iconText: "󰩺"
        foreground: mesh.urgent
        accent: mesh.urgent
      }
      Action { target: profileList.network + ":deleteCancel"; text: strings.t("cancel") }
    }

    Input {
      width: parent.width
      target: profileList.network + ":profileName"
      maximumLength: 40
      placeholderText: strings.t("profile.new")
      text: mesh.profileName
      onTextEdited: { mesh.profileName = text; mesh.profileProblem = "" }
      onAccepted: {
        if (mesh.renaming !== "") mesh.activate(profileList.network + ":profileRename")
        else if (text.trim() !== "") { mesh.inputLeft(); mesh.cursor = profileList.network + ":profileCopy" }
      }
    }
    Note {
      visible: mesh.profileProblem !== ""
      text: visible ? strings.t(mesh.profileProblem) : ""
      color: mesh.urgent
    }
    Note {
      visible: profileList.typing && mesh.renaming === ""
      text: strings.t("profile.intro")
    }
    Flow {
      visible: profileList.typing
      width: parent.width
      spacing: Style.space(8)

      Action {
        visible: mesh.renaming !== ""
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        target: profileList.network + ":profileRename"
        text: strings.t("profile.rename")
        iconText: "󰄬"
      }
      Action {
        visible: mesh.renaming === ""
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        target: profileList.network + ":profileCopy"
        text: strings.t("profile.copy")
        iconText: "󰆏"
      }
      Action {
        visible: mesh.renaming === ""
        enabled: !service.busy
        opacity: enabled ? 1 : 0.5
        target: profileList.network + ":profileFresh"
        text: strings.t("profile.fresh")
        iconText: "󰐕"
      }
      Action { target: profileList.network + ":profileCancel"; text: strings.t("cancel") }
    }
  }

  // The name, secret and address of a private network.
  component NetworkForm: Column {
    id: form

    required property string network
    readonly property var info: service.networks[network]
    readonly property var draft: service.drafts[network]
    property bool revealed: false

    spacing: Style.space(8)

    PanelSectionHeader {
      text: strings.t("form").toUpperCase()
      foreground: mesh.foreground
      fontFamily: mesh.fontFamily
    }
    Note { visible: !form.info.ready; text: strings.t("form.intro") }

    Repeater {
      model: ["name", "secret", "ipv4"]

      RowLayout {
        id: field
        required property string modelData

        width: form.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          Layout.preferredWidth: Style.space(90)
          text: strings.t("form." + field.modelData + ".label")
          color: mesh.foreground
          font.family: mesh.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
        }
        Input {
          target: form.network + ":" + field.modelData
          Layout.fillWidth: true
          maximumLength: field.modelData === "secret" ? 200 : 64
          password: field.modelData === "secret"
          revealed: form.revealed
          placeholderText: {
            if (field.modelData === "ipv4" && (!form.info.ready || form.info.network)) return strings.t("form.automatic")
            return form.info.ready ? strings.t("form.unchanged") : ""
          }
          text: Model.fieldValue(form.draft, form.info, field.modelData)
          onTextEdited: mesh.setField(form.network, field.modelData, text)
          onAccepted: mesh.activate(form.network + ":save")
        }
        PanelActionButton {
          visible: field.modelData === "secret"
          iconText: form.revealed ? "󰈉" : "󰈈"
          tooltipText: strings.t(form.revealed ? "form.hide" : "form.show")
          foreground: mesh.foreground
          fontFamily: mesh.fontFamily
          fontSize: Style.font.body
          onClicked: form.revealed = !form.revealed
        }
      }
    }
  }
}
