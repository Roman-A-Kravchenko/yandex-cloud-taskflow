"""Exercise cloud-init launcher without network, cloud credentials or Docker."""
from importlib.util import module_from_spec, spec_from_file_location
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

root = Path(__file__).resolve().parents[1]
spec = spec_from_file_location("launch", root / "terraform/templates/launch.py")
launch = module_from_spec(spec)
spec.loader.exec_module(launch)


class LauncherTest(unittest.TestCase):
    def test_api_and_worker(self):
        config = dict(image="registry.example/test@sha256:" + "a"*64, host="test.internal",
                      database="database", api="reader", worker="publisher",
                      bucket="private-history", static_url="https://example.test",
                      queue="https://queue.example.test", queue_name="events")

        def read(name, token):
            self.assertEqual(token, "mock")
            if name == "database":
                return {"password": "space @!"}
            return {"AWS_ACCESS_KEY_ID": name, "AWS_SECRET_ACCESS_KEY": "test-secret",
                    "EXTRA": "must not propagate"}

        with tempfile.TemporaryDirectory() as tmp, patch.object(launch, "ROOT", Path(tmp)), \
                patch.object(launch, "secret", side_effect=read), \
                patch.object(launch, "metadata", return_value="instance-1"), \
                patch.object(launch.subprocess, "run"), patch.object(launch.os, "execvp") as execute:
            for role in ["api", "worker"]:
                launch.start(role, config, "mock")
                args = execute.call_args.args[1]
                self.assertEqual(args[-1], role)
                self.assertNotIn("test-secret", " ".join(args))
                self.assertNotIn("space", " ".join(args))
                self.assertEqual("8080:8080" in args, role == "api")
                values = json.loads((Path(tmp) / (role + ".json")).read_text())
                self.assertEqual(values["AWS_ACCESS_KEY_ID"], config[role])
                self.assertNotIn("EXTRA", values)
                self.assertIn("sslmode=verify-full", values["DATABASE_URL"])
                self.assertIn("space%20%40%21@", values["DATABASE_URL"])
                self.assertEqual("QUEUE_URL" in values, role == "worker")
                self.assertEqual("HISTORY_BUCKET" in values, role == "api")


if __name__ == "__main__":
    unittest.main()
