#!/usr/bin/env python3
"""Unit tests for dots/.local/bin/adb-connect-all and unified wrappers."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
BIN = REPO / "dots/.local/bin"
TOOL = BIN / "adb-connect-all"


FAKE_ADB = r'''#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path

log_path = Path(os.environ["FAKE_ADB_LOG"])
state_path = Path(os.environ["FAKE_ADB_STATES"])
props_path = Path(os.environ["FAKE_ADB_PROPS"])
behavior = json.loads(os.environ.get("FAKE_ADB_BEHAVIOR", "{}"))

args = sys.argv[1:]
with log_path.open("a", encoding="utf-8") as fh:
    fh.write(json.dumps(args) + "\n")

states = json.loads(state_path.read_text()) if state_path.exists() else {}
props = json.loads(props_path.read_text()) if props_path.exists() else {}

if not args or args == ["start-server"] or args == ["kill-server"]:
    raise SystemExit(0)

if args[:2] == ["devices", "-l"]:
    print("List of devices attached")
    for serial, info in states.items():
        st = info["state"]
        extra = ""
        if st == "device":
            m = info.get("model", "").replace("-", "_")
            d = info.get("device", "")
            if m:
                extra += f" model:{m}"
            if d:
                extra += f" device:{d}"
        print(f"{serial:<24} {st}{extra}")
    raise SystemExit(0)

if args[0] == "connect" and len(args) == 2:
    ep = args[1]
    act = behavior.get(ep, "ok" if ep in props else "fail")
    if act == "hang":
        time.sleep(30)
    if act == "fail":
        print(f"cannot connect to {ep}: Connection refused")
        raise SystemExit(0)
    if act == "unauthorized":
        states[ep] = {"state": "unauthorized"}
    elif act == "offline":
        states[ep] = {"state": "offline"}
    else:
        meta = props.get(ep, {})
        states[ep] = {"state": "device", "model": meta.get("model", ""), "device": meta.get("device", "")}
    state_path.write_text(json.dumps(states))
    print(f"connected to {ep}")
    raise SystemExit(0)

if args[0] == "disconnect" and len(args) == 2:
    ep = args[1]
    states.pop(ep, None)
    state_path.write_text(json.dumps(states))
    print(f"disconnected {ep}")
    raise SystemExit(0)

if args[0] == "-s" and len(args) >= 4 and args[2] == "shell":
    serial = args[1]
    st = states.get(serial, {}).get("state")
    if st != "device":
        # Simulate real adb stall/failure if someone mistakenly shells into unauthorized!
        print(f"error: device {st}", file=sys.stderr)
        raise SystemExit(1)
    meta = props.get(serial, {})
    print(f"M={meta.get('model', '')}")
    print(f"D={meta.get('device', '')}")
    print(f"S={meta.get('serial', '')}")
    print(f"K={meta.get('sdk', '36')}")
    raise SystemExit(0)

raise SystemExit(0)
'''


class AdbConnectAllTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="adb-connect-all-test-")
        self.root = Path(self.tmp.name)
        self.log = self.root / "adb.jsonl"
        self.states = self.root / "states.json"
        self.props = self.root / "props.json"
        self.endpoints = self.root / "endpoints"
        self.devices_cfg = self.root / "devices.json"
        self.devices_cfg.write_text(json.dumps({
            "phonea": {
                "name": "Test Phone A",
                "ports": [6666, 5555],
                "models": ["TEST-MODEL-A", "TEST_MODEL_A"],
                "devices": ["deva"],
                "serials": ["TESTSERA01"],
                "aliases": ["phonea", "primary", "deva"],
                "keywords": ["phone-a", "test-model-a", "deva"],
                "lan_hints": ["192.168.50.110"],
            },
            "phoneb": {
                "name": "Test Phone B",
                "ports": [7777, 5555],
                "models": ["TEST-MODEL-B", "TEST_MODEL_B"],
                "devices": ["devb"],
                "serials": ["TESTSERB02"],
                "aliases": ["phoneb", "secondary", "devb"],
                "keywords": ["phone-b", "test-model-b", "devb"],
                "lan_hints": ["192.168.50.122"],
            },
            "phonec": {
                "name": "Test Phone C",
                "ports": [22222, 5555],
                "models": ["TEST-MODEL-C", "TEST_MODEL_C"],
                "devices": ["devc"],
                "serials": ["TESTSERC03"],
                "aliases": ["phonec", "tablet-c"],
                "keywords": ["phonec", "test-model-c"],
                "lan_hints": ["192.168.50.118"],
            },
        }))
        self.states.write_text("{}")
        self.props.write_text("{}")

        self.fake_adb = self.root / "adb"
        self.fake_adb.write_text(FAKE_ADB)
        self.fake_adb.chmod(0o755)

        self.fake_ts = self.root / "tailscale"
        self.ts_json = self.root / "tailscale.json"
        self.fake_ts.write_text(
            "#!/usr/bin/env python3\n"
            "import os, sys\n"
            "from pathlib import Path\n"
            "p = Path(os.environ['FAKE_TS_JSON'])\n"
            "if not p.exists(): raise SystemExit(1)\n"
            "print(p.read_text())\n"
        )
        self.fake_ts.chmod(0o755)

        self.fake_avahi = self.root / "avahi-browse"
        self.fake_avahi.write_text("#!/bin/sh\nexit 0\n")
        self.fake_avahi.chmod(0o755)

        self.env = {
            **os.environ,
            "ANDROID_ADB_BINARY": str(self.fake_adb),
            "ADB_TAILSCALE_BINARY": str(self.fake_ts),
            "ADB_AVAHI_BINARY": str(self.fake_avahi),
            "ADB_KNOWN_ENDPOINTS_FILE": str(self.endpoints),
            "ADBC_DEVICES_FILE": str(self.devices_cfg),
            "ADB_CONNECT_ALL_TOOL": str(TOOL),
            "ADB_SKIP_TCP_PROBE": "1",
            "FAKE_ADB_LOG": str(self.log),
            "FAKE_ADB_STATES": str(self.states),
            "FAKE_ADB_PROPS": str(self.props),
            "FAKE_TS_JSON": str(self.ts_json),
        }

    def tearDown(self):
        self.tmp.cleanup()

    def adb_calls(self):
        return [json.loads(l) for l in self.log.read_text().splitlines()] if self.log.exists() else []

    def run_tool(self, *args, tool=TOOL, behavior=None, timeout=12):
        env = dict(self.env)
        if behavior is not None:
            env["FAKE_ADB_BEHAVIOR"] = json.dumps(behavior)
        return subprocess.run([str(tool), *args], env=env, capture_output=True, text=True, timeout=timeout)

    def test_tailscale_dynamic_ip_and_lan_curaddr_dedup(self):
        # Phone A moved to a brand-new Tailscale IP 100.99.55.44 with CurAddr 192.168.50.155
        self.ts_json.write_text(json.dumps({
            "BackendState": "Running",
            "Self": {"HostName": "archlinux", "Online": True, "TailscaleIPs": ["100.64.0.71"]},
            "Peer": {
                "p1": {
                    "HostName": "phone-a",
                    "DNSName": "phone-a.tail.ts.net.",
                    "OS": "android",
                    "Online": True,
                    "CurAddr": "192.168.50.155:44123",
                    "TailscaleIPs": ["100.99.55.44"],
                },
                "p2": {
                    "HostName": "phone-b",
                    "DNSName": "phone-b-1.tail.ts.net.",
                    "OS": "linux",
                    "Online": True,
                    "CurAddr": "",
                    "TailscaleIPs": ["100.64.0.99"],
                },
                "p3": {
                    "HostName": "workstation",
                    "DNSName": "desktop-box.tail.ts.net.",
                    "OS": "linux",
                    "Online": True,
                    "TailscaleIPs": ["100.64.0.104"],
                },
            },
        }))
        self.props.write_text(json.dumps({
            "192.168.50.155:6666": {"model": "TEST-MODEL-A", "device": "deva", "serial": "TESTSERA01", "sdk": "37"},
            "100.64.0.99:7777": {"model": "TEST-MODEL-B", "device": "devb", "serial": "TESTSERB02", "sdk": "36"},
        }))
        # Simulate Phone B's old LAN hint being unreachable (away from home) so dynamic Tailscale IP wins!
        res = self.run_tool(
            "phonea", "phoneb", "--no-scan", "--json",
            behavior={"192.168.50.122:7777": "fail", "192.168.50.122:5555": "fail", "192.168.50.110:6666": "fail"},
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        serials = {d["serial"] for d in data["devices"] if d["state"] == "device"}
        # Phone A preferred CurAddr LAN route; Phone B connected via new dynamic Tailscale IP; workstation ignored!
        self.assertIn("192.168.50.155:6666", serials)
        self.assertIn("100.64.0.99:7777", serials)
        self.assertNotIn("100.64.0.104:5555", serials)
        # Saved endpoints cache updated automatically
        saved_txt = self.endpoints.read_text()
        self.assertIn("192.168.50.155:6666|TEST-MODEL-A|37", saved_txt)
        self.assertIn("100.64.0.99:7777|TEST-MODEL-B|36", saved_txt)

    def test_unauthorized_never_stalls_and_deduplicates_lan_tailscale_twin(self):
        self.ts_json.write_text(json.dumps({
            "BackendState": "Running",
            "Self": {"HostName": "archlinux", "Online": True, "TailscaleIPs": ["100.64.0.71"]},
            "Peer": {
                "p1": {
                    "HostName": "phone-b",
                    "DNSName": "phone-b-1.tail.ts.net.",
                    "OS": "linux",
                    "Online": True,
                    "CurAddr": "192.168.50.122:41641",
                    "TailscaleIPs": ["100.64.0.37"],
                },
            },
        }))
        # Both LAN and Tailscale endpoints start out unauthorized
        self.states.write_text(json.dumps({
            "192.168.50.122:7777": {"state": "unauthorized"},
            "100.64.0.37:7777": {"state": "unauthorized"},
        }))
        res = self.run_tool("phoneb", "--no-scan", "--json")
        self.assertEqual(res.returncode, 3)
        data = json.loads(res.stdout)
        # Deduplicated twin down to single LAN unauthorized entry, and NEVER shelled into it!
        self.assertEqual(len(data["devices"]), 1)
        self.assertEqual(data["devices"][0]["serial"], "192.168.50.122:7777")
        self.assertEqual(data["deduplicated"], ["100.64.0.37:7777"])
        self.assertFalse(any("shell" in c for c in self.adb_calls()))

    def test_tailscale_unavailable_falls_back_to_lan_and_custom_port_22222(self):
        # tailscale.json missing -> simulates Tailscale daemon stopped
        self.props.write_text(json.dumps({
            "192.168.50.118:22222": {"model": "TEST-MODEL-C", "device": "devc", "serial": "TESTSERC03", "sdk": "33"},
        }))
        res = self.run_tool("phonec", "--no-scan", "--json")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertFalse(data["tailscaleAvailable"])
        self.assertEqual(data["devices"][0]["serial"], "192.168.50.118:22222")
        self.assertEqual(data["devices"][0]["key"], "phonec")

    def test_hanging_endpoint_bounded_by_timeout_without_blocking_others(self):
        self.props.write_text(json.dumps({
            "192.168.50.118:22222": {"model": "TEST-MODEL-C", "device": "devc", "serial": "TESTSERC03", "sdk": "33"},
        }))
        res = self.run_tool(
            "192.0.2.55:5555", "192.168.50.118:22222",
            "--no-scan", "--timeout", "0.4", "--json",
            behavior={"192.0.2.55:5555": "hang"},
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertTrue(any(d["serial"] == "192.168.50.118:22222" and d["state"] == "device" for d in data["devices"]))

    def test_wrappers_adbc_list_and_resolve(self):
        self.states.write_text(json.dumps({
            "192.168.50.110:6666": {"state": "device", "model": "TEST-MODEL-A", "device": "deva"},
        }))
        r_list = self.run_tool("list", tool=BIN / "adbc")
        self.assertEqual(r_list.returncode, 0)
        self.assertIn("192.168.50.110:6666", r_list.stdout)

        r_res = self.run_tool("--resolve", "phonea", "--no-scan")
        self.assertEqual(r_res.returncode, 0)
        self.assertEqual(r_res.stdout.strip(), "192.168.50.110:6666")


if __name__ == "__main__":
    unittest.main()
