import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import monitor


class MonitorTest(unittest.TestCase):
    def test_two_failures_and_three_successes(self):
        state = {}
        messages = []
        def send(lines, failed):
            messages.append(failed)
            return True
        for ok in (False, True, False, False, False, True, True):
            monitor.tick(state, {"clinic": ok}, send)
        self.assertEqual(messages, [True])
        monitor.tick(state, {"clinic": True}, send)
        self.assertEqual(messages, [True, False])

    def test_an_undelivered_access_event_is_retried(self):
        state = {}
        self.assertFalse(monitor.tick(state, {"access": False}, lambda *args: False))
        self.assertTrue(monitor.tick(state, {"access": True}, lambda *args: True))
        self.assertEqual(state["sent"], ["access"])

    def test_missed_heartbeat(self):
        with patch("monitor.Path.open", side_effect=OSError):
            checks = monitor.logs({"heartbeat": 10}, 100)
        self.assertFalse(checks["silence"])
        state = {}
        monitor.tick(state, checks, lambda *args: True)
        self.assertEqual(state["sent"], ["silence"])

    def test_lost_reply_is_checked_before_another_write(self):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "session.json"
            monitor.save(path, {"user": "test", "cookie": "session", "login": 600})
            writes = []
            def action(cookie, name, **args):
                if name == "tick":
                    writes.append(args)
                    raise TimeoutError
                return writes[:]
            with patch("monitor.rpc", return_value={"userId": "test"}), patch("monitor.action", action):
                self.assertFalse(monitor.check_private(path, {}, 600)["save"])
                self.assertTrue(monitor.check_private(path, {}, 630)["save"])
                self.assertEqual(len(writes), 1)
                self.assertNotIn("pending", json.loads(path.read_text()))

    def test_one_stale_copy(self):
        rows = [dict(kind="directory", lastCutAt=1000000, lastSuccessAt=1010000),
                dict(kind="s3", lastCutAt=999999, lastSuccessAt=1010000)]
        data = json.dumps({"ok": True, "copies": {"targets": rows}})
        with patch("monitor.request", return_value=(data, None)):
            self.assertEqual(monitor.public(6400), {"directory": True, "health": True, "s3": False})

    def test_a_copy_in_progress_or_retrying_is_not_a_missing_copy(self):
        rows = [dict(kind="directory", lastCutAt=1000000, lastSuccessAt=1010000, lastError="Retry the copy.", stale=False),
                dict(kind="points", lastCutAt=1000000, lastSuccessAt=1010000, stale=True, inProgress=True)]
        data = json.dumps({"ok": True, "copies": {"targets": rows}})
        with patch("monitor.request", return_value=(data, None)):
            self.assertEqual(monitor.public(1000 + 72 * 60), {"directory": True, "health": True, "s3": True})


if __name__ == "__main__":
    unittest.main()
