import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "Model.js" as Model

// What the networks are doing, and the commands that change it. One change runs
// at a time, since each may ask for the password.
Item {
  id: service

  property int refreshIntervalSec: 60
  property bool watching: false
  property var strings: null

  property var networks: Model.each(Model.blank)
  property var drafts: Model.each(Model.noChanges)

  // Versions pacman would install that have a known hole: { network: version }.
  property var flaws: ({})

  // The change under way: its network, and the running state and boot setting
  // it is heading for, so a switch moves when it is clicked.
  property string busyNetwork: ""
  property var heading: ({})
  readonly property bool busy: busyNetwork !== ""

  // Saved, but still shown as a change until the report has the new peers.
  property string savedNetwork: ""

  property string errorNetwork: ""
  property string errorText: ""

  // A change went through.
  signal changed(string network)

  readonly property string helper: decodeURIComponent(String(Qt.resolvedUrl("bin/mesh")).replace(/^file:\/\//, ""))

  function unitOf(network) { return Model.ABOUT[network].unit }
  function labelOf(network) { return Model.ABOUT[network].label }

  function refresh() {
    if (!statusProcess.running) statusProcess.running = true
  }

  function lookUpFlaws() {
    if (!flawsProcess.running) flawsProcess.running = true
  }

  function setDraft(network, draft) {
    var next = Object.assign({}, drafts)
    next[network] = draft
    drafts = next
  }

  function showError(network, message) {
    errorNetwork = message === "" ? "" : network
    errorText = message
  }

  // `input` goes to the command's stdin, for what must not show in its arguments.
  function change(network, command, target, input) {
    if (busy) return
    showError("", "")
    heading = target || {}
    busyNetwork = network
    changeProcess.input = input || ""
    changeProcess.stdinEnabled = changeProcess.input !== ""
    changeProcess.command = ["env", "LC_ALL=C"].concat(command)
    changeProcess.running = true
  }

  // pkexec with the reason spelled out in the password prompt.
  function changeAsRoot(network, reason, command, target, input) {
    change(network, ["bash", "-c",
      'omarchy-shell -q omarchy.polkit expect "$*" "$0" < /dev/null; exec pkexec "$@"', reason].concat(command), target, input)
  }

  function start(network) {
    if (networks[network].unit) change(network, ["systemctl", "start", unitOf(network)], { running: true })
    else changeAsRoot(network, strings.t("ask.setup").arg(labelOf(network)), [helper, "setup", network], { running: true, boot: true })
  }
  function stop(network) { change(network, ["systemctl", "stop", unitOf(network)], { running: false }) }
  function restart(network) { change(network, ["systemctl", "restart", unitOf(network)], { running: true }) }

  function setBoot(network, on) {
    changeAsRoot(network, strings.t(on ? "ask.bootOn" : "ask.bootOff").arg(labelOf(network)),
      ["/usr/bin/systemctl", on ? "enable" : "disable", unitOf(network)], { boot: on })
  }

  function saveChanges(network) {
    var draft = drafts[network]
    if (Model.changes(draft) === 0) return
    var target = networks[network].ready ? { saved: true } : { saved: true, running: true, boot: true }
    changeAsRoot(network, strings.t("ask." + Model.ABOUT[network].list).arg(labelOf(network)),
      [helper, "change", network], target, Model.request(draft))
  }

  // request: { do: "use" | "copy" | "fresh" | "rename" | "delete", id, name }
  function changeProfile(network, request) {
    changeAsRoot(network, strings.t("ask.profile").arg(labelOf(network)), [helper, "profile", network],
      request.do === "use" ? { profile: request.id } : {}, JSON.stringify(request))
  }

  function grantAccess(network) {
    changeAsRoot(network, strings.t("ask.access").arg(labelOf(network)), [helper, "grant", network], {})
  }

  // Installing, removing, and editing a file happen in a terminal, where pacman
  // and the AUR build can be watched and answered.
  function inTerminal(command) {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", command])
  }

  function install(network) {
    inTerminal(Model.ABOUT[network].install + " && sudo " + Util.shellQuote(helper) + " setup " + network)
  }

  function uninstall(network) {
    inTerminal("sudo " + Util.shellQuote(helper) + " teardown " + network
      + " && omarchy-pkg-drop " + Model.ABOUT[network].packages)
  }

  function editConfig(network) {
    inTerminal("sudoedit " + Util.shellQuote(networks[network].config)
      + " && sudo systemctl daemon-reload && sudo systemctl try-restart " + unitOf(network))
  }

  function showLogs(network) {
    Quickshell.execDetached(["omarchy-launch-tui", "--title=" + labelOf(network),
      "journalctl", "-u", unitOf(network), "-n", "200", "-f"])
  }

  function copy(value) {
    Quickshell.execDetached(["wl-copy", "--", String(value)])
  }

  Timer {
    interval: (service.watching ? 5 : service.refreshIntervalSec) * 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: service.refresh()
  }

  // A daemon needs a moment before its address and peers are there.
  Timer {
    id: settled
    interval: 1500
    onTriggered: service.refresh()
  }

  Timer {
    interval: 15000
    running: statusProcess.running
    onTriggered: statusProcess.running = false
  }

  Process {
    id: statusProcess
    command: [service.helper, "status"]
    stdout: StdioCollector { id: statusOutput; waitForEnd: true }
    onExited: function(exitCode) {
      var report = exitCode === 0 ? Model.parseStatus(statusOutput.text) : null
      if (!report) return
      // Rows are rebuilt on assignment, so leave them alone when nothing changed.
      if (JSON.stringify(report) !== JSON.stringify(service.networks)) service.networks = report
      if (service.savedNetwork !== "" && !service.busy) {
        service.setDraft(service.savedNetwork, Model.noChanges())
        service.savedNetwork = ""
      }
    }
  }

  Process {
    id: flawsProcess
    command: [service.helper, "flaws"]
    stdout: StdioCollector { id: flawsOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) service.flaws = Model.parseFlaws(flawsOutput.text)
    }
  }

  Process {
    id: changeProcess
    property string input: ""
    onStarted: {
      if (!stdinEnabled) return
      write(input)
      input = ""
      stdinEnabled = false
    }
    stdout: StdioCollector { id: changeOutput; waitForEnd: true }
    stderr: StdioCollector { id: changeError; waitForEnd: true }
    onExited: function(exitCode) {
      var network = service.busyNetwork
      if (exitCode === 0) {
        if (service.heading.saved) service.savedNetwork = network
        service.changed(network)
      } else {
        var failure = Model.failure(exitCode, changeError.text + "\n" + changeOutput.text)
        service.showError(network, failure.cancelled ? service.strings.t("cancelled")
          : (failure.text || service.strings.t("failed")))
      }
      finished.restart()
    }
  }

  // Hold the switch where it was heading until a fresh report is in.
  Timer {
    id: finished
    interval: 700
    onTriggered: {
      service.busyNetwork = ""
      service.refresh()
      settled.restart()
    }
  }
}
