"""python3 -m unittest, from the plugin folder: python3 tests/test_mesh.py"""
import importlib.machinery
import importlib.util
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


class Root(unittest.TestCase):
    def test_needs_root(self):
        result = subprocess.run([HELPER, "grant"], capture_output=True, text=True)
        self.assertEqual((result.returncode, result.stderr.strip()), (1, "This needs root."))

    def test_status_is_json(self):
        report = json.loads(subprocess.run([HELPER, "status"], capture_output=True, text=True, check=True).stdout)
        self.assertEqual(sorted(report), ["mycelium", "yggdrasil"])


if __name__ == "__main__":
    unittest.main()
