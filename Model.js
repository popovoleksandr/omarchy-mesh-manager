.pragma library

var NETWORKS = ["yggdrasil", "mycelium"]

function blank() {
  return { known: false, installed: false, unit: false, state: "checking", boot: false,
           address: "", access: "unavailable", peers: [], config: "" }
}

function text(value, limit) {
  return String(value === undefined || value === null ? "" : value).replace(/[\x00-\x1f\x7f]/g, "").slice(0, limit)
}

// One word for what the panel shows: missing, running, starting, failed, stopped.
function stateOf(raw) {
  if (!raw.installed) return "missing"
  // A unit that keeps dying waits in auto-restart between attempts.
  if (raw.active === "failed" || raw.sub === "auto-restart") return "failed"
  if (raw.active === "active" || raw.active === "reloading") return "running"
  if (raw.active === "activating") return "starting"
  return "stopped"
}

function parsePeer(raw) {
  var states = ["up", "connecting", "down", "off"]
  var latency = Number(raw.latencyMs)
  return {
    uri: text(raw.uri, 300),
    state: states.indexOf(raw.state) === -1 ? "down" : raw.state,
    configured: raw.configured === true,
    latencyMs: isFinite(latency) && latency > 0 ? latency : 0
  }
}

// The helper's report, or null when it can't be read.
function parseStatus(output) {
  var report
  try { report = JSON.parse(output) } catch (error) { return null }
  if (!report || typeof report !== "object") return null
  var result = {}
  for (var i = 0; i < NETWORKS.length; i++) {
    var raw = report[NETWORKS[i]]
    if (!raw || typeof raw !== "object") return null
    var peers = Array.isArray(raw.peers) ? raw.peers.slice(0, 200).map(parsePeer) : []
    // A steady order, so rows don't jump between refreshes.
    peers.sort(function(a, b) {
      if (a.configured !== b.configured) return a.configured ? -1 : 1
      return a.uri < b.uri ? -1 : (a.uri > b.uri ? 1 : 0)
    })
    result[NETWORKS[i]] = {
      known: true,
      installed: raw.installed === true,
      unit: raw.unit === true,
      state: stateOf(raw),
      boot: raw.boot === true,
      address: text(raw.address, 64),
      access: raw.access === "ok" || raw.access === "denied" ? raw.access : "unavailable",
      peers: peers,
      config: text(raw.config, 300)
    }
  }
  return result
}

function connected(peers) {
  return peers.filter(function(peer) { return peer.state === "up" }).length
}

// ---- peer changes not saved yet: { add: [uri], remove: [uri] } ----

function samePeer(uri) {
  return String(uri).split("?")[0].replace(/\/+$/, "").toLowerCase()
}

function holds(list, uri) {
  return list.some(function(other) { return samePeer(other) === samePeer(uri) })
}

function without(list, uri) {
  return list.filter(function(other) { return samePeer(other) !== samePeer(uri) })
}

function changes(draft) {
  return draft.add.length + draft.remove.length
}

function ipv4(host) {
  var parts = host.split(".")
  return parts.length === 4 && parts.every(function(part) { return /^(0|[1-9][0-9]{0,2})$/.test(part) && Number(part) < 256 })
}

function ipv6(host) {
  if (!/^[0-9A-Fa-f:]+$/.test(host) || /:::/.test(host)) return false
  var halves = host.split("::")
  if (halves.length > 2) return false
  var groups = 0
  for (var i = 0; i < halves.length; i++) {
    if (halves[i] === "") {
      if (halves.length === 1) return false
      continue
    }
    var parts = halves[i].split(":")
    for (var j = 0; j < parts.length; j++) if (!/^[0-9A-Fa-f]{1,4}$/.test(parts[j])) return false
    groups += parts.length
  }
  return halves.length === 2 ? groups < 8 : groups === 8
}

// Why an address can't be added, as a string key; empty when it can. The
// helper checks again as root.
function peerProblem(network, uri, peers, draft) {
  if (network === "mycelium") {
    var match = uri.match(/^(?:tcp|quic):\/\/(?:\[([^\]]+)\]|([0-9.]+)):([0-9]{1,5})$/)
    if (!match || !(match[1] ? ipv6(match[1]) : ipv4(match[2])) || Number(match[3]) < 1 || Number(match[3]) > 65535)
      return "peer.invalidMycelium"
  } else if (!/^(tcp|tls|quic|ws|wss|unix|socks|sockstls):\/\/[!#$%&()*+,\-.\/0-9:;=?@A-Z\[\]_a-z~]{1,290}$/.test(uri)) {
    return "peer.invalidYggdrasil"
  }
  if (holds(draft.add, uri)) return "peer.duplicate"
  var there = peers.some(function(peer) { return peer.configured && samePeer(peer.uri) === samePeer(uri) })
  return there && !holds(draft.remove, uri) ? "peer.duplicate" : ""
}

function addPeer(draft, uri) {
  // Adding back a peer marked for removal only takes the mark off.
  if (holds(draft.remove, uri)) return { add: draft.add, remove: without(draft.remove, uri) }
  return { add: draft.add.concat([uri]), remove: draft.remove }
}

function togglePeer(draft, uri) {
  if (holds(draft.add, uri)) return { add: without(draft.add, uri), remove: draft.remove }
  if (holds(draft.remove, uri)) return { add: draft.add, remove: without(draft.remove, uri) }
  return { add: draft.add, remove: draft.remove.concat([uri]) }
}

// Live peers with the unsaved changes over them.
function rows(peers, draft) {
  var result = peers.map(function(peer) {
    return { uri: peer.uri, state: peer.state, latencyMs: peer.latencyMs, configured: peer.configured,
             mark: peer.configured && holds(draft.remove, peer.uri) ? "removed" : "" }
  })
  draft.add.forEach(function(uri) {
    result.push({ uri: uri, state: "new", latencyMs: 0, configured: true, mark: "added" })
  })
  return result
}

function saveArguments(draft) {
  var result = []
  draft.add.forEach(function(uri) { result.push("--add", uri) })
  draft.remove.forEach(function(uri) { result.push("--remove", uri) })
  return result
}

// What went wrong with a command: cancelled, or the last line it printed.
function failure(exitCode, output) {
  var lines = String(output || "").split("\n").map(function(line) { return line.trim() }).filter(Boolean)
  if (exitCode === 126 || exitCode === 127 || /access denied|interactive authentication required|not authorized/i.test(output))
    return { cancelled: true, text: "" }
  return { cancelled: false, text: text(lines.length ? lines[lines.length - 1] : "", 200) }
}
