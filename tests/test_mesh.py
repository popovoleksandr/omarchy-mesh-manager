"""python3 -m unittest, from the plugin folder: python3 tests/test_mesh.py"""
import importlib.machinery
import importlib.util
import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest

HELPER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bin", "mesh")
loader = importlib.machinery.SourceFileLoader("mesh", HELPER)
mesh = importlib.util.module_from_spec(importlib.util.spec_from_loader("mesh", loader))
loader.exec_module(mesh)

A, B, C = "tls://1.2.3.4:443", "tcp://[2001:db8::1]:9001", "quic://example.org:65535"


class Peers(unittest.TestCase):
    def test_yggdrasil_addresses(self):
        for uri in (A, B, C, "tls://h:1?key=ab&priority=2", "unix:///run/x.sock", "socks://p:1/h:2"):
            self.assertTrue(mesh.valid_peer("yggdrasil", uri), uri)
        for uri in ("", "http://h:1", "tls://", 'tls://h:1"', "tls://h:1\n]", "tls://h 1", "--x", "tls://h:1\\", "tls://h:1<b>"):
            self.assertFalse(mesh.valid_peer("yggdrasil", uri), uri)

    def test_mycelium_addresses(self):
        for uri in ("tcp://1.2.3.4:9651", "quic://[2a01::2]:9651"):
            self.assertTrue(mesh.valid_peer("mycelium", uri), uri)
        # Mycelium refuses to start on any of these.
        for uri in ("tcp://example.com:9651", "ws://1.2.3.4:1", "tcp://1.2.3:1", "tcp://1.2.3.4:0",
                    "tcp://1.2.3.4:70000", "tcp://[1.2.3.4]:1", "tcp://1.2.3.4:1 --no-tun", "tcp://1.2.3.4:1\n"):
            self.assertFalse(mesh.valid_peer("mycelium", uri), uri)

    def test_change(self):
        self.assertEqual(mesh.changed_peers([A, B], [C, A + "?x=1"], [B]), [A, C])


class Config(unittest.TestCase):
    def edit(self, body, add=(), remove=()):
        text = "{\n  # keep me\n" + body + "\n  IfName: auto\n}\n"
        return mesh.edit_peers(text, list(add), list(remove))

    def test_empty_list(self):
        self.assertIn(f'  Peers: [\n    "{A}"\n  ]\n', self.edit("  Peers: []", [A]))

    def test_comments_stay(self):
        body = f"  Peers: [\n    # Berlin\n    {A}\n    // Paris\n    \"{B}\",\n    /* [old] */\n  ]"
        out = self.edit(body, [C], [A])
        for part in ("# keep me", "# Berlin", "// Paris", "/* [old] */", B, C):
            self.assertIn(part, out)
        self.assertNotIn(A, out)

    def test_other_peer_settings_untouched(self):
        body = f"  InterfacePeers: {{ eth0: [ \"{A}\" ] }}\n  # Peers: [ no ]\n  Peers: [\"{A}\", \"{B}\"]"
        out = self.edit(body, [], [A])
        self.assertIn(f'InterfacePeers: {{ eth0: [ "{A}" ] }}', out)
        self.assertIn(f'Peers: ["{B}"]', out)

    def test_missing_list(self):
        with self.assertRaises(mesh.MeshError):
            self.edit("  Listen: []", [A])

    @unittest.skipUnless(shutil.which("yggdrasil"), "needs yggdrasil")
    def test_real_config_keeps_key_and_mode(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "yggdrasil.conf")
            for extra in ((), ("-json",)):
                with open(path, "w") as file:
                    subprocess.run(["yggdrasil", "-genconf", *extra], stdout=file, check=True)
                os.chmod(path, 0o640)
                before = mesh.ygg_settings(path)
                mesh.write_ygg_peers(path, [A, B, C + "?priority=3"], [])
                mesh.write_ygg_peers(path, [], [B, C])
                after = mesh.ygg_settings(path)
                self.assertEqual(after.pop("Peers"), [A])
                before.pop("Peers")
                self.assertEqual(after, before)
                self.assertEqual(os.stat(path).st_mode & 0o777, 0o640)
                self.assertEqual(os.stat(path + ".mesh-manager.bak").st_mode & 0o777, 0o640)
                self.assertEqual(sorted(os.listdir(folder)), ["yggdrasil.conf", "yggdrasil.conf.mesh-manager.bak"])


class Unit(unittest.TestCase):
    LISTING = "# /etc/systemd/system/mycelium.service\n" + mesh.MYC_UNIT_TEXT

    def test_unit(self):
        arguments, source = mesh.unit_command(self.LISTING)
        rest, peers = mesh.split_peers(arguments)
        self.assertEqual(source, "/etc/systemd/system/mycelium.service")
        self.assertEqual(rest, ["/usr/bin/mycelium", "--tun-name", "mycelium", "-k", "%S/mycelium/key.bin"])
        self.assertEqual(len(peers), 10)
        self.assertTrue(all(mesh.valid_peer("mycelium", uri) for uri in peers))

    def test_dropin_wins_and_round_trips(self):
        rest = ["/usr/bin/mycelium", "-k", "/a b/key", "--tun-name", "mycelium"]
        listing = f"{self.LISTING}\n\n# {mesh.MYC_DROPIN}\n{mesh.dropin_text(rest, ['tcp://1.2.3.4:9651'])}"
        arguments, source = mesh.unit_command(listing)
        self.assertEqual(source, mesh.MYC_DROPIN)
        self.assertEqual(mesh.split_peers(arguments), (rest, ["tcp://1.2.3.4:9651"]))

    def test_no_peers_leaves_no_flag(self):
        self.assertNotIn("--peers", mesh.dropin_text(["/usr/bin/mycelium"], []))

    def test_flags_after_peers_stay(self):
        self.assertEqual(mesh.split_peers(["m", "--peers", "a", "b", "--no-tun", "--peers=c"]),
                         (["m", "--no-tun"], ["a", "b", "c"]))


CJDNS = """{
  // keep me
  "privateKey": "ab", // "connectTo": {
  "interfaces": {
    "UDPInterface": [
      {
        "bind": "0.0.0.0:1",
        "connectTo": {
          /* "1.1.1.1:1": {}, */
          // Berlin
          "1.2.3.4:5": {"password": "a}b", "publicKey": "KEY"},
          "1.2.3.5:5": {"password": "\\"", "publicKey": "KEY"}
        }
      },
      {
        "bind": "[::]:1",
        "connectTo": {
        }
      }
    ]
  }
}
""".replace("KEY", "x" * 52 + ".k")
CJDNS_PLAIN = {"privateKey": "ab", "interfaces": {"UDPInterface": [
    {"bind": "0.0.0.0:1", "connectTo": {"1.2.3.4:5": {"password": "a}b", "publicKey": "x" * 52 + ".k"},
                                        "1.2.3.5:5": {"password": '"', "publicKey": "x" * 52 + ".k"}}},
    {"bind": "[::]:1", "connectTo": {}}]}}


class Cjdns(unittest.TestCase):
    def read(self, text):
        """The JSON left once comments are gone, as cjdroute --cleanconf prints it."""
        return json.loads("\n".join(line for line in text.splitlines() if not line.strip().startswith(("//", "/*")))
                          .replace(' // "connectTo": {', ""))

    def test_edits_only_the_peers(self):
        self.assertEqual(self.read(CJDNS), CJDNS_PLAIN)
        new = {"password": "p", "publicKey": "y" * 52 + ".k"}
        for add, remove in (([("9.9.9.9:9", new)], []), ([("[2001:db8::1]:9", new)], []), ([], ["1.2.3.4:5"]), ([], ["1.2.3.5:5"]),
                            ([], ["1.2.3.4:5", "1.2.3.5:5"]), ([("9.9.9.9:9", new), ("[2001:db8::1]:9", new)], ["1.2.3.4:5", "1.2.3.5:5"])):
            text, expected = mesh.edit_cjdns(CJDNS, CJDNS_PLAIN, add, remove)
            self.assertEqual(self.read(text), expected)
            for comment in ("// keep me", '/* "1.1.1.1:1": {}, */', "// Berlin"):
                self.assertIn(comment, text)
        four, six = expected["interfaces"]["UDPInterface"]
        self.assertEqual((list(four["connectTo"]), list(six["connectTo"])), (["9.9.9.9:9"], ["[2001:db8::1]:9"]))

    def test_unknown_peer(self):
        for uri in ("9.9.9.9:9", "not an address"):
            with self.assertRaises(mesh.MeshError):
                mesh.edit_cjdns(CJDNS, CJDNS_PLAIN, [], [uri])

    def test_peer(self):
        good = {"address": "1.2.3.4:5", "password": "p", "publicKey": "x" * 52 + ".k"}
        self.assertEqual(mesh.cjdns_peer(good)[0], "1.2.3.4:5")
        for field, bad in (("address", "example.org:1"), ("address", "1.2.3.4"), ("address", None), ("password", ""),
                           ("password", "a\nb"), ("password", ["a"]), ("publicKey", "x.k"), ("login", "a\x00")):
            with self.assertRaises(mesh.MeshError, msg=(field, bad)):
                mesh.cjdns_peer({**good, field: bad})

    def test_flaw(self):
        self.assertEqual([mesh.cjdns_flaw(text) for text in ("Cjdns version: 22.3", "22.4", "cjdns 23.0", "")], ["22.3", "", "", ""])


NPUB = "npub1qmc3cvfz0yu2hx96nq3gp55zdan2qclealn7xshgr448d3nh6lks7zel98"


class Fips(unittest.TestCase):
    PEER = {"npub": NPUB, "addresses": [{"transport": "udp", "addr": "example.org:2121"}], "connect_policy": "auto_connect"}
    HEAD = "# keep me\nnode:\n  identity:\n    # persistent: true\n"

    def test_key(self):
        self.assertEqual(mesh.fips_node(NPUB), "00dc7a5def9255b47f79a701993d8ecf")
        for bad in (NPUB[:-1] + "9", NPUB[:-1], NPUB.upper(), "nsec" + NPUB[4:], "", None):
            self.assertEqual(mesh.fips_node(bad), "", bad)

    def test_key_is_kept(self):
        for text in (self.HEAD, "node:\n  identity:\n    nsec: x\n", "node:\n  mtu: 1\n", "peers: []\n"):
            self.assertIn("\n    persistent: true\n", "\n" + mesh.keep_fips_key(text))

    @unittest.skipUnless(importlib.util.find_spec("yaml"), "needs python-yaml")
    def test_edits_only_the_peers(self):
        import yaml
        block = self.HEAD + "peers:\n  # Berlin\n  - npub: a\n    addresses:\n      - addr: x:1 # fast\n\n  - npub: b\n# the end\nlast: 1\n"
        flow = self.HEAD + "peers: [{npub: a}, {npub: b}]\nlast: 1\n"
        for text in (block, flow, self.HEAD + "peers: []\nlast: 1\n", self.HEAD + "peers:\nlast: 1\n", self.HEAD + "last: 1\n"):
            before = yaml.safe_load(text)
            count = len(before.get("peers") or [])
            for add in ([], [self.PEER]):
                for drop in ([], [0], [1], [0, 1]):
                    if len(drop) > count or max(drop, default=-1) >= count or not (add or drop):
                        continue
                    changed = mesh.edit_fips(text, add, drop)
                    peers = [peer for index, peer in enumerate(before.get("peers") or []) if index not in drop] + add
                    self.assertEqual(yaml.safe_load(changed), {**before, "peers": peers}, changed)
                    self.assertIn("# keep me", changed)


class EasyTier(unittest.TestCase):
    TEXT = ('# mine\ndhcp = true # auto\n\n[network_identity]\n# the name\nnetwork_name = "a"\nnetwork_secret = "b"\n\n'
            '[[peer]]\nuri = "tcp://h:1"\n\n# cabin\n[[peer]]\nuri = "wss://r/x"\n\n[flags]\nmtu = 1300 # small\n')

    def test_edits_only_what_was_asked(self):
        import tomllib
        before = tomllib.loads(self.TEXT)
        for add, remove, settings in ((["udp://n:2"], [], {}), ([], ["tcp://h:1/"], {}), ([], ["wss://R:443/x"], {}),
                                      ([], ["tcp://h:1", "wss://r/x"], {"name": 'q"\\ é😀'}), ([], [], {"secret": "# ]"}),
                                      ([], [], {"ipv4": "10.0.0.5/24"}), (["udp://n:2"], ["tcp://h:1"], {"ipv4": ""})):
            changed = mesh.edit_easytier(self.TEXT, add, remove, settings)
            self.assertEqual(tomllib.loads(changed), mesh.easytier_after(before, add, remove, settings), changed)
            for comment in ("# mine", "# the name", "# cabin", "# small"):
                self.assertIn(comment, changed)

    def test_settings(self):
        self.assertEqual(mesh.easytier_changes({"ipv4": "10.0.0.5"}), {"ipv4": "10.0.0.5/24"})
        for bad in ({"name": ""}, {"name": "a\nb"}, {"name": "a" * 65}, {"secret": 1}, {"ipv4": "10.0.0.256"}, {"ipv4": "::1"}):
            with self.assertRaises(mesh.MeshError, msg=bad):
                mesh.easytier_changes(bad)


class ZeroTier(unittest.TestCase):
    def test_networks(self):
        found = mesh.zerotier_networks([
            {"nwid": "1" * 16, "name": "home", "status": "OK", "assignedAddresses": ["fd00::1/88", "10.1.1.2/24"]},
            {"nwid": "2" * 16, "name": "", "status": "ACCESS_DENIED", "assignedAddresses": []}, {"nwid": "3" * 16, "status": "NEW"}])
        self.assertEqual([(item["label"], item["state"], item["note"]) for item in found],
                         [("home · " + "1" * 16, "up", "10.1.1.2"), ("2" * 16, "waiting", ""), ("3" * 16, "down", "")])


class Request(unittest.TestCase):
    def test_request(self):
        read = lambda text: mesh.read_request(io.StringIO(text))
        self.assertEqual(read('{"add": ["a"], "settings": {"name": "b"}}'), (["a"], [], {"name": "b"}))
        for bad in ("", "[]", "{}", "{", '{"add": "a"}', '{"remove": [1]}', '{"settings": []}', '{"add": ["' + "a" * mesh.MAX_REQUEST + '"]}',
                    json.dumps({"add": ["a"] * (mesh.MAX_PEERS + 1)})):
            with self.assertRaises(mesh.MeshError, msg=bad[:40]):
                read(bad)


class Root(unittest.TestCase):
    def test_needs_root(self):
        for action in ("change", "setup", "teardown", "grant"):
            result = subprocess.run([HELPER, action, "fips"], input='{"add": []}', capture_output=True, text=True)
            self.assertEqual((result.returncode, result.stderr.strip()), (1, "This needs root."), action)

    def test_unknown_network(self):
        for arguments in (["change", "nope"], ["change"], ["grant"], ["change", "fips", "--add"], []):
            self.assertNotEqual(subprocess.run([HELPER, *arguments], input="", capture_output=True, text=True).returncode, 0, arguments)

    def test_status_is_json(self):
        report = json.loads(subprocess.run([HELPER, "status"], capture_output=True, text=True, check=True).stdout)
        self.assertEqual(sorted(report), ["cjdns", "easytier", "fips", "mycelium", "yggdrasil", "zerotier"])


if __name__ == "__main__":
    unittest.main()
