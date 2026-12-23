import os
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import probe


def target(*states):
    return {"status": {"zoneStatuses": [{"status": value} for value in states]}}


class ProbeTest(unittest.TestCase):
    def setUp(self):
        env = dict(ALB_ID="lb", BACKEND_ID="bg", TARGET_ID="tg", FOLDER_ID="folder",
                   HEALTH_URL="http://192.0.2.1/health", DEPLOYMENT="test")
        p = patch.dict(os.environ, env)
        p.start()
        self.addCleanup(p.stop)
        self.ctx = SimpleNamespace(token={"access_token": "mock"})

    def test_counts_targets_once(self):
        states = [target("HEALTHY", "HEALTHY"), target("UNHEALTHY", "PARTIALLY_HEALTHY"),
                  target("UNHEALTHY", "UNHEALTHY")]
        self.assertEqual(probe.healthy_count({"targetStates": states}), 2)
        self.assertEqual(probe.healthy_count({"targetStates": []}), 0)
        with self.assertRaises(ValueError):
            probe.healthy_count({"targetStates": [target()]})

    @patch("probe.call")
    def test_ok(self, call):
        call.side_effect = [{"status": "ok"}, {"targetStates": [target("HEALTHY")]},
                            {"writtenMetricsCount": "3"}]
        result = probe.handler({}, self.ctx)
        self.assertEqual(result["up"], 1)
        self.assertEqual(result["healthy"], 1)
        self.assertEqual(call.call_args_list[0].args, ("http://192.0.2.1/health",))
        self.assertTrue(call.call_args_list[1].args[0].endswith("/lb/targetStates/bg/tg"))
        self.assertEqual(call.call_args.args[2]["metrics"][0]["labels"]["deployment"], "test")

    @patch("probe.call")
    def test_down(self, call):
        call.side_effect = [TimeoutError(), {"targetStates": []}, {"metrics_written": 3}]
        result = probe.handler({}, self.ctx)
        self.assertEqual((result["up"], result["healthy"]), (0, 0))

    @patch("probe.call")
    def test_missing_target_data(self, call):
        call.side_effect = [{"status": "ok"}, PermissionError(), {"metrics_written": 2}]
        with self.assertRaises(RuntimeError):
            probe.handler({}, self.ctx)
        metrics = call.call_args.args[2]["metrics"]
        self.assertEqual({m["name"] for m in metrics}, {"taskflow.up", "taskflow.probe_ms"})

    @patch("probe.call", return_value={"writtenMetricsCount": 0})
    def test_partial_write(self, call):
        with self.assertRaises(RuntimeError):
            probe.write("folder", "mock", {}, {"up": 0})

    @patch("probe.write")
    @patch("probe.call", return_value={"access_token": "mock"})
    @patch("probe.os.uname", create=True, return_value=SimpleNamespace(nodename="vm"))
    @patch("probe.shutil.disk_usage", return_value=SimpleNamespace(used=10, total=100))
    @patch("probe.Path.read_text", side_effect=['{"folder":"f","deployment":"test"}',
                                              "MemTotal: 100 kB\nMemAvailable: 25 kB\n"])
    def test_vm(self, read, disk, host, get, write):
        probe.sample_vm()
        self.assertEqual(write.call_args.args[3], {"ram_percent": 75, "disk_percent": 10})
