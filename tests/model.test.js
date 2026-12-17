// node tests/model.test.js
const fs = require("node:fs"), path = require("node:path"), vm = require("node:vm")
const test = require("node:test"), assert = require("node:assert")
const M = {}
vm.createContext(M)
vm.runInContext(fs.readFileSync(path.join(__dirname, "../Model.js"), "utf8").replace(/^\.pragma.*/, ""), M)
const plain = (x) => JSON.parse(JSON.stringify(x))
const same = (a, b) => assert.deepStrictEqual(plain(a), plain(b))
const none = M.noChanges()
const base = { installed: true, unit: true, active: "active", sub: "running", boot: true, address: "200::1", access: "ok", peers: [], config: "/c" }
const all = (make) => Object.fromEntries(M.NETWORKS.map(network => [network, make(network)]))
const report = (y) => M.parseStatus(JSON.stringify({ ...all(() => base), yggdrasil: { ...base, ...y } }))

test("states", () => {
  const state = (y) => report(y).yggdrasil.state
  assert.equal(state({}), "running")
  assert.equal(state({ installed: false }), "missing")
  assert.equal(state({ active: "activating", sub: "auto-restart" }), "failed")
  assert.equal(state({ active: "activating", sub: "start" }), "starting")
  assert.equal(state({ active: "inactive" }), "stopped")
})

test("unreadable reports are ignored", () => {
  for (const bad of ["", "[]", "{}", "null", '{"yggdrasil":1}']) assert.equal(M.parseStatus(bad), null)
  for (const bad of ["", "[]", "null", '{"other":"1"}']) same(M.parseFlaws(bad), {})
  same(M.parseFlaws('{"cjdns":"22.3"}'), { cjdns: "22.3" })
})

test("peers are bounded and in a steady order", () => {
  const peers = report({ peers: [{ uri: "tls://b", configured: true, state: "up", latencyMs: 2 }, { uri: "tls://a\n<img>", state: "odd", latencyMs: "x" },
    { uri: "tls://a", configured: true, state: "down" }] }).yggdrasil.peers
  same(peers.map(p => p.uri), ["tls://a", "tls://b", "tls://a<img>"])
  same([peers[2].state, peers[2].latencyMs], ["down", 0])
  assert.equal(report({ peers: Array(500).fill({ uri: "x".repeat(999) }) }).yggdrasil.peers.length, 200)
})

test("peer addresses", () => {
  const ok = (n, u) => assert.equal(M.peerProblem(n, u, [], none), "", u)
  const no = (n, u) => assert.notEqual(M.peerProblem(n, u, [], none), "", u)
  ok("yggdrasil", "tls://example.org:443?key=ab"); ok("yggdrasil", "tcp://[2001:db8::1]:1")
  no("yggdrasil", "example.org:443"); no("yggdrasil", 'tls://a"b:1'); no("yggdrasil", "tls://a b")
  ok("mycelium", "tcp://1.2.3.4:9651"); ok("mycelium", "quic://[2a01:4f8:212:fa6::2]:9651"); ok("mycelium", "quic://[1:2:3:4:5:6:7:8]:1")
  no("mycelium", "tcp://example.com:9651"); no("mycelium", "tcp://1.2.3.256:1"); no("mycelium", "tcp://1.2.3.4:65536")
  no("mycelium", "tcp://[1:2]:1"); no("mycelium", "tcp://[::1::]:1"); no("mycelium", "tls://1.2.3.4:1")
})

test("unsaved changes", () => {
  const live = [{ uri: "tls://a:1", configured: true, state: "up", latencyMs: 0 }]
  assert.equal(M.peerProblem("yggdrasil", "tls://A:1?x=1", live, none), "peers.duplicate")
  const removed = M.togglePeer(none, "tls://a:1")
  same(removed, { add: [], remove: ["tls://a:1"], settings: {} })
  assert.equal(M.peerProblem("yggdrasil", "tls://a:1", live, removed), "")
  same(M.addPeer("yggdrasil", removed, "tls://a:1"), none)
  const both = M.addPeer("yggdrasil", removed, "tls://b:1")
  same(M.rows(live, both).map(r => r.mark), ["removed", "added"])
  same(JSON.parse(M.request(both)), { add: ["tls://b:1"], remove: ["tls://a:1"], settings: {} })
  same(M.togglePeer(both, "tls://b:1"), removed)
})

test("a password after ? is sent but not shown", () => {
  const draft = M.addPeer("yggdrasil", none, "tls://b:1?password=x")
  assert.equal(M.rows([], draft)[0].label, "tls://b:1")
  same(JSON.parse(M.request(draft)).add, ["tls://b:1?password=x"])
})

test("cjdns peers, as people paste them", () => {
  const key = "x".repeat(52) + ".k", peer = `"1.2.3.4:5": {"password": "p", "publicKey": "${key}", "peerName": "anna", "contact": "y"}`
  for (const typed of [peer, peer + ",", `{${peer}}`, ` {\n${peer}\n} `]) {
    const [entry] = M.readEntry("cjdns", typed)
    same(entry, { uri: "1.2.3.4:5", label: "anna · 1.2.3.4:5", value: { address: "1.2.3.4:5", password: "p", publicKey: key, peerName: "anna" } })
  }
  assert.equal(M.readEntry("cjdns", `${peer}, "[2001:db8::1]:9": {"password": "p", "publicKey": "${key}"}`).length, 2)
  for (const bad of ["1.2.3.4:5", "{}", "[]", peer.replace("1.2.3.4:5", "example.org:5"), peer.replace(".k", ""), peer.replace('"p"', '""'), peer.replace('"p"', "1")])
    assert.equal(M.peerProblem("cjdns", bad, [], none), "invalid.cjdns", bad)
  const live = [{ uri: "1.2.3.4:5", configured: true, state: "up" }]
  assert.equal(M.peerProblem("cjdns", peer, live, none), "peers.duplicate")
  // Taken out and put back with a new password: both have to reach the helper.
  const replaced = M.addPeer("cjdns", M.togglePeer(none, "1.2.3.4:5"), peer)
  same([replaced.remove, replaced.add.length], [["1.2.3.4:5"], 1])
})

test("FIPS peers", () => {
  const npub = "npub1qmc3cvfz0yu2hx96nq3gp55zdan2qclealn7xshgr448d3nh6lks7zel98", value = { npub, address: "h.org:2121", transport: "udp" }
  for (const typed of [`${npub} h.org:2121`, `${npub}@h.org:2121`, `${npub} udp h.org:2121`]) same(M.readEntry("fips", typed)[0].value, value)
  same(M.readEntry("fips", `${npub} 1.2.3.4:1 tcp`)[0].value, { npub, address: "1.2.3.4:1", transport: "tcp" })
  for (const bad of [npub, "h.org:2121", `${npub} h.org`, `${npub} h.org:0`, `${npub} h.org:1 x`, `${npub.slice(1)} h.org:1`]) assert.equal(M.readEntry("fips", bad), null, bad)
})

test("EasyTier and ZeroTier entries", () => {
  for (const uri of ["tcp://h:1", "udp://[2001:db8::1]:2", "wss://r.example/x", "txt://r.example"]) assert.ok(M.readEntry("easytier", uri), uri)
  for (const uri of ["h:1", "ftp://h:1", "tcp://a b", 'tcp://a"']) assert.equal(M.readEntry("easytier", uri), null, uri)
  assert.equal(M.readEntry("zerotier", " 8056C2E21C000001 ")[0].value, "8056c2e21c000001")
  for (const id of ["8056c2e21c00000", "8056c2e21c00000g", "-D8056c2e21c0000"]) assert.equal(M.readEntry("zerotier", id), null, id)
  assert.equal(M.peerProblem("zerotier", "8056c2e21c000001", [{ uri: "8056c2e21c000001", configured: true }], none), "networks.duplicate")
})

test("EasyTier's own network", () => {
  const fresh = { ready: false, network: null }, live = { ready: true, network: { name: "home", ipv4: "" } }
  let draft = M.setField(none, fresh, "name", "home")
  assert.equal(M.draftProblem(fresh, draft), "form.needed")
  draft = M.setField(draft, fresh, "secret", "s")
  assert.equal(M.draftProblem(fresh, draft), "")
  same(JSON.parse(M.request(draft)).settings, { name: "home", secret: "s" })
  assert.equal(M.changes(M.setField(M.setField(none, live, "ipv4", "10.0.0.5"), live, "ipv4", "")), 0)
  assert.equal(M.draftProblem(live, M.setField(none, live, "ipv4", "10.0.0.")), "form.ipv4")
  assert.equal(M.draftProblem(live, M.setField(none, live, "ipv4", "10.0.0.5/24")), "")
  assert.equal(M.draftProblem(live, M.setField(none, live, "name", "")), "form.needed")
  assert.equal(M.fieldValue(none, live, "name"), "home")
})

test("each network has its strings", () => {
  for (const language of ["en", "ru"]) {
    const strings = JSON.parse(fs.readFileSync(path.join(__dirname, `../i18n/${language}.json`), "utf8"))
    for (const network of M.NETWORKS) {
      const about = M.ABOUT[network]
      for (const key of ["install." + network, "invalid." + network, "none." + network, `state.${about.list}`, `ask.${about.list}`, `${about.list}.off`,
        `${about.list}.denied`, `${about.list}.duplicate`, ...(about.find ? ["find." + network] : [])]) assert.ok(strings[key], `${language} ${key}`)
    }
  }
})

test("profiles", () => {
  const { profiles } = report({ profiles: [{ id: "first", name: "", active: true }, { id: "a1", name: "Work\n", active: "yes" }] }).yggdrasil
  same(profiles, [{ id: "first", name: "", active: true }, { id: "a1", name: "Work", active: false }])
  same(report({}).yggdrasil.profiles, [])
  const problem = (name, id) => M.profileProblem(profiles, name, "Default", id || "")
  same(["Home", " ", "work ", "default"].map(name => problem(name)), ["", "profile.needed", "profile.duplicate", "profile.duplicate"])
  same([problem("WORK", "a1"), problem("Work", "first")], ["", "profile.duplicate"])
})

test("failures", () => {
  assert.equal(M.failure(126, "").cancelled, true)
  assert.equal(M.failure(1, "Failed to stop x.service: Access denied").cancelled, true)
  same(M.failure(1, "a\nNo Peers list found\n"), { cancelled: false, text: "No Peers list found" })
})

test("every string the panel asks for exists", () => {
  const strings = JSON.parse(fs.readFileSync(path.join(__dirname, "../i18n/en.json")))
  const source = ["Panel.qml", "Service.qml", "Model.js"].map(f => fs.readFileSync(path.join(__dirname, "..", f), "utf8")).join("\n")
  const used = [...source.matchAll(/"((?:state|add|peers?|profiles?|install|summary|save|uninstall|ask)\.[A-Za-z]+)"/g)].map(m => m[1])
  for (const key of used) assert.ok(key in strings, key)
  for (const s of ["checking", "running", "starting", "failed", "stopped"]) assert.ok("state." + s in strings)
  for (const s of ["up", "connecting", "down", "off", "new"]) assert.ok("peer." + s in strings)
})
