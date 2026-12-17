// node tests/model.test.js
const fs = require("node:fs"), path = require("node:path"), vm = require("node:vm")
const test = require("node:test"), assert = require("node:assert")
const M = {}
vm.createContext(M)
vm.runInContext(fs.readFileSync(path.join(__dirname, "../Model.js"), "utf8").replace(/^\.pragma.*/, ""), M)
const plain = (x) => JSON.parse(JSON.stringify(x))
const same = (a, b) => assert.deepStrictEqual(plain(a), plain(b))
const none = { add: [], remove: [] }
const base = { installed: true, unit: true, active: "active", sub: "running", boot: true, address: "200::1", access: "ok", peers: [], config: "/c" }
const report = (y) => M.parseStatus(JSON.stringify({ yggdrasil: { ...base, ...y }, mycelium: base }))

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
  assert.equal(M.peerProblem("yggdrasil", "tls://A:1?x=1", live, none), "peer.duplicate")
  const removed = M.togglePeer(none, "tls://a:1")
  same(removed, { add: [], remove: ["tls://a:1"] })
  assert.equal(M.peerProblem("yggdrasil", "tls://a:1", live, removed), "")
  same(M.addPeer(removed, "tls://a:1"), none)
  const both = M.addPeer(removed, "tls://b:1")
  same(M.rows(live, both).map(r => r.mark), ["removed", "added"])
  same(M.saveArguments(both), ["--add", "tls://b:1", "--remove", "tls://a:1"])
  same(M.togglePeer(both, "tls://b:1"), removed)
})

test("failures", () => {
  assert.equal(M.failure(126, "").cancelled, true)
  assert.equal(M.failure(1, "Failed to stop x.service: Access denied").cancelled, true)
  same(M.failure(1, "a\nNo Peers list found\n"), { cancelled: false, text: "No Peers list found" })
})

test("every string the panel asks for exists", () => {
  const strings = JSON.parse(fs.readFileSync(path.join(__dirname, "../i18n/en.json")))
  const source = ["Panel.qml", "Service.qml", "Model.js"].map(f => fs.readFileSync(path.join(__dirname, "..", f), "utf8")).join("\n")
  const used = [...source.matchAll(/"((?:state|peers?|install|summary|save|uninstall|ask)\.[A-Za-z]+)"/g)].map(m => m[1])
  for (const key of used) assert.ok(key in strings, key)
  for (const s of ["checking", "missing", "running", "starting", "failed", "stopped"]) assert.ok("state." + s in strings)
  for (const s of ["up", "connecting", "down", "off", "new"]) assert.ok("peer." + s in strings)
})
