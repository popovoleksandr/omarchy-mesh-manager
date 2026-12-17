.pragma library

// What sets each network apart. `list` is what its settings list: peers to
// connect to, or networks to join. `install` runs in a terminal.
var ABOUT = {
  yggdrasil: { label: "Yggdrasil", unit: "yggdrasil.service", list: "peers", restarts: true,
    install: "omarchy-pkg-add yggdrasil", packages: "yggdrasil", example: "tls://example.org:443",
    find: "https://publicpeers.neilalexander.dev/" },
  mycelium: { label: "Mycelium", unit: "mycelium.service", list: "peers", restarts: true,
    install: "omarchy-pkg-aur-add mycelium", packages: "mycelium", example: "tcp://192.0.2.1:9651" },
  cjdns: { label: "cjdns", unit: "cjdns.service", list: "peers", restarts: true,
    install: "omarchy-pkg-add cjdns", packages: "cjdns", example: '"192.0.2.1:1234": {"password": …, "publicKey": …}' },
  fips: { label: "FIPS", unit: "fips.service", list: "peers", restarts: true,
    install: "omarchy-pkg-add python-yaml && omarchy-pkg-aur-add fips", packages: "fips", example: "npub1… example.org:2121",
    find: "https://learn.fips.network/lessons/13-try-it" },
  easytier: { label: "EasyTier", unit: "easytier.service", list: "peers", restarts: true, form: true,
    install: "omarchy-pkg-add easytier-core easytier-cli", packages: "easytier-core easytier-cli", example: "tcp://example.org:11010" },
  zerotier: { label: "ZeroTier", unit: "zerotier-one.service", list: "networks", restarts: false,
    install: "omarchy-pkg-add zerotier-one", packages: "zerotier-one", example: "8056c2e21c000001",
    find: "https://my.zerotier.com/" }
}
var NETWORKS = Object.keys(ABOUT)

function each(make) {
  var result = {}
  NETWORKS.forEach(function(network) { result[network] = make(network) })
  return result
}

function blank() {
  return { known: false, installed: false, unit: false, state: "checking", boot: false, ready: true,
           address: "", id: "", access: "unavailable", peers: [], config: "", flaw: "", network: null, profiles: [] }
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
  var states = ["up", "connecting", "waiting", "unknown", "down", "off"]
  var latency = Number(raw.latencyMs)
  var uri = text(raw.uri, 300)
  return {
    uri: uri,
    label: text(raw.label, 300) || uri,
    note: text(raw.note, 64),
    node: raw.node === true,
    state: states.indexOf(raw.state) === -1 ? "down" : raw.state,
    configured: raw.configured === true,
    latencyMs: isFinite(latency) && latency > 0 ? latency : 0
  }
}

function parseProfile(raw) {
  return { id: text(raw.id, 40), name: text(raw.name, 40), active: raw.active === true }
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
      return a.label < b.label ? -1 : (a.label > b.label ? 1 : 0)
    })
    result[NETWORKS[i]] = {
      known: true,
      installed: raw.installed === true,
      unit: raw.unit === true,
      state: stateOf(raw),
      boot: raw.boot === true,
      ready: raw.ready !== false,
      address: text(raw.address, 64),
      id: text(raw.id, 80),
      access: raw.access === "ok" || raw.access === "denied" ? raw.access : "unavailable",
      peers: peers,
      config: text(raw.config, 300),
      flaw: text(raw.flaw, 20),
      network: raw.network && typeof raw.network === "object"
        ? { name: text(raw.network.name, 64), ipv4: text(raw.network.ipv4, 20) } : null,
      profiles: Array.isArray(raw.profiles) ? raw.profiles.slice(0, 50).map(parseProfile) : []
    }
  }
  return result
}

function parseFlaws(output) {
  var found, result = {}
  try { found = JSON.parse(output) } catch (error) { return result }
  NETWORKS.forEach(function(network) { if (found && found[network]) result[network] = text(found[network], 20) })
  return result
}

function connected(peers) {
  return peers.filter(function(peer) { return peer.state === "up" }).length
}

// Other computers on the network, where the daemon lists them.
function machines(peers) {
  return peers.filter(function(peer) { return peer.node }).length
}

// ---- changes not saved yet ----
// add holds { uri, label, value }, where value is what the helper gets;
// remove holds uris; settings holds only the fields that were edited.

function noChanges() {
  return { add: [], remove: [], settings: {} }
}

function samePeer(uri) {
  return String(uri).split("?")[0].replace(/\/+$/, "").toLowerCase()
}

function holds(list, uri) {
  return list.some(function(other) { return samePeer(other.uri || other) === samePeer(uri) })
}

function without(list, uri) {
  return list.filter(function(other) { return samePeer(other.uri || other) !== samePeer(uri) })
}

function changes(draft) {
  return draft.add.length + draft.remove.length + Object.keys(draft.settings).length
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

function port(value) {
  return /^[0-9]{1,5}$/.test(value) && Number(value) > 0 && Number(value) < 65536
}

// "host:port", where the host has to be an IP address if `numeric`.
function endpoint(value, numeric) {
  var match = String(value).match(/^(?:\[([^\]]+)\]|([^:\s\/@]+)):([0-9]+)$/)
  if (!match || !port(match[3])) return false
  if (match[1]) return ipv6(match[1])
  return ipv4(match[2]) || (!numeric && /^[0-9A-Za-z]([0-9A-Za-z.-]{0,252})$/.test(match[2]))
}

// The block cjdns users hand each other: "ip:port": { "password": …, "publicKey": … },
// one or more of them, with or without braces around and commas after.
function readCjdns(typed) {
  var inner = typed.trim().replace(/,$/, ""), block = null
  if (inner.charAt(0) !== "{") inner = "{" + inner + "}"
  try { block = JSON.parse(inner) } catch (error) { return null }
  var entries = Object.keys(block).map(function(address) {
    var peer = block[address]
    if (!endpoint(address, true) || !peer || typeof peer !== "object" || typeof peer.password !== "string" || peer.password === ""
      || !/^[0-9a-z]{52}\.k$/.test(peer.publicKey)) return null
    var value = { address: address, password: peer.password, publicKey: peer.publicKey }
    if (typeof peer.login === "string") value.login = peer.login
    if (typeof peer.peerName === "string") value.peerName = peer.peerName
    return { uri: address, label: value.peerName ? text(value.peerName, 60) + " · " + address : address, value: value }
  })
  return entries.length === 0 || entries.indexOf(null) !== -1 ? null : entries
}

// npub, address and transport in any of the ways FIPS writes them down.
function readFips(typed) {
  var parts = typed.trim().replace(/^(udp|tcp):\/\//, "$1 ").replace("@", " ").split(/\s+/)
  var transport = "udp", npub = "", address = ""
  for (var i = 0; i < parts.length; i++) {
    if (parts[i] === "udp" || parts[i] === "tcp") transport = parts[i]
    else if (/^npub1[02-9ac-hj-np-z]{58}$/.test(parts[i]) && npub === "") npub = parts[i]
    else if (endpoint(parts[i], false) && address === "") address = parts[i]
    else return null
  }
  if (npub === "" || address === "") return null
  return [{ uri: npub, label: npub.slice(0, 8) + "..." + npub.slice(-4) + " · " + address,
            value: { npub: npub, address: address, transport: transport } }]
}

// What was typed as entries to add, or null when it doesn't fit the network.
// The helper checks again as root.
function readEntry(network, typed) {
  if (network === "cjdns") return readCjdns(typed)
  if (network === "fips") return readFips(typed)
  var uri = typed.trim(), fits = false
  if (network === "zerotier") {
    uri = uri.toLowerCase()
    fits = /^[0-9a-f]{16}$/.test(uri)
  } else if (network === "mycelium") {
    fits = /^(tcp|quic):\/\//.test(uri) && endpoint(uri.replace(/^[a-z]+:\/\//, ""), true)
  } else {
    var schemes = network === "yggdrasil" ? "tcp|tls|quic|ws|wss|unix|socks|sockstls" : "tcp|udp|wg|ws|wss|quic|faketcp|http|https|txt|srv"
    fits = new RegExp("^(" + schemes + ")://[!#$%&()*+,\\-./0-9:;=?@A-Z\\[\\]_a-z~]{1,290}$").test(uri)
  }
  // Options after ? can hold a password, so they stay out of the list.
  return fits ? [{ uri: uri, label: uri.split("?")[0], value: uri }] : null
}

// Why an entry can't be added, as a string key; empty when it can.
function peerProblem(network, typed, peers, draft) {
  var entries = readEntry(network, typed)
  if (!entries) return "invalid." + network
  var taken = entries.some(function(entry) {
    var there = peers.some(function(peer) { return peer.configured && samePeer(peer.uri) === samePeer(entry.uri) })
    return holds(draft.add, entry.uri) || (there && !holds(draft.remove, entry.uri))
  })
  return taken ? ABOUT[network].list + ".duplicate" : ""
}

function addPeer(network, draft, typed) {
  return readEntry(network, typed).reduce(function(next, entry) {
    // Adding back an address marked for removal only takes the mark off. With
    // cjdns and FIPS the rest of the entry may differ, so it replaces the old one.
    if (holds(next.remove, entry.uri) && typeof entry.value === "string")
      return { add: next.add, remove: without(next.remove, entry.uri), settings: next.settings }
    return { add: next.add.concat([entry]), remove: next.remove, settings: next.settings }
  }, draft)
}

function togglePeer(draft, uri) {
  if (holds(draft.add, uri)) return { add: without(draft.add, uri), remove: draft.remove, settings: draft.settings }
  return { add: draft.add, settings: draft.settings,
           remove: holds(draft.remove, uri) ? without(draft.remove, uri) : draft.remove.concat([uri]) }
}

// ---- EasyTier's own network: name, secret, and a fixed IPv4 or none ----

// Edited fields only; back to what is in force means not edited.
function setField(draft, info, field, value) {
  var settings = Object.assign({}, draft.settings)
  var now = field === "secret" ? "" : (info.network ? info.network[field] : undefined)
  if (value === now || (now === undefined && value === "")) delete settings[field]
  else settings[field] = value
  return { add: draft.add, remove: draft.remove, settings: settings }
}

function fieldValue(draft, info, field) {
  if (draft.settings[field] !== undefined) return draft.settings[field]
  return field !== "secret" && info.network ? info.network[field] : ""
}

// Why the changes can't be saved yet, as a string key.
function draftProblem(info, draft) {
  var settings = draft.settings
  if (!info.ready && (!settings.name || !settings.secret)) return "form.needed"
  if (settings.name !== undefined && settings.name.trim() === "") return "form.needed"
  if (settings.ipv4 && !ipv4(settings.ipv4.replace(/\/([0-9]|[12][0-9]|3[0-2])$/, ""))) return "form.ipv4"
  return ""
}

// Why a profile can't have this name, as a string key. `first` is what the one
// without a name is shown as, and `id` the profile being renamed.
function profileProblem(profiles, name, first, id) {
  var typed = name.trim().toLowerCase()
  if (typed === "") return "profile.needed"
  return profiles.some(function(profile) { return profile.id !== id && (profile.name || first).toLowerCase() === typed })
    ? "profile.duplicate" : ""
}

// Live peers with the unsaved changes over them.
function rows(peers, draft) {
  var result = peers.map(function(peer) {
    return Object.assign({}, peer, { mark: peer.configured && holds(draft.remove, peer.uri) ? "removed" : "" })
  })
  draft.add.forEach(function(entry) {
    result.push({ uri: entry.uri, label: entry.label, note: "", node: false, state: "new", latencyMs: 0, configured: true, mark: "added" })
  })
  return result
}

// What the helper reads from stdin. Never an argument: it can hold passwords.
function request(draft) {
  return JSON.stringify({ add: draft.add.map(function(entry) { return entry.value }), remove: draft.remove, settings: draft.settings })
}

// What went wrong with a command: cancelled, or the last line it printed.
function failure(exitCode, output) {
  var lines = String(output || "").split("\n").map(function(line) { return line.trim() }).filter(Boolean)
  if (exitCode === 126 || exitCode === 127 || /access denied|interactive authentication required|not authorized/i.test(output))
    return { cancelled: true, text: "" }
  return { cancelled: false, text: text(lines.length ? lines[lines.length - 1] : "", 200) }
}
