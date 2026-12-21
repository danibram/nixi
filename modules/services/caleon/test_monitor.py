import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import monitor


def reading(t, temp=20, **fields):
    room = dict(id=0, type="living", name="Salón", season="heating", mode="regular",
                temperature=f"{temp}°C", tset="21,5°C", outputs=[{"on": True}])
    room.update(fields)
    return {"updated": t, "rooms": [room], "error": None}


class MonitorTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "state.json"
        fake = patch.object(monitor, "notify", return_value=True)
        self.send = fake.start()
        self.addCleanup(fake.stop)

    def test_server_outage_and_recovery(self):
        for t in (1000, 1060, 1119):
            monitor.tick(self.path, None, t)
        self.send.assert_not_called()
        for t in (1120, 1180, 1240):
            monitor.tick(self.path, None, t)
        self.send.assert_called_once()
        self.assertIn("servidor", self.send.call_args.args[2])
        monitor.tick(self.path, reading(1300), 1300)
        monitor.tick(self.path, reading(1360), 1360)
        self.assertEqual(self.send.call_count, 2)
        self.assertEqual(self.send.call_args.args[1], "success")

    def test_device_timeout_and_frozen_reading(self):
        data = dict(reading(1000), error="failure")
        for t in (1000, 1060, 1120):
            monitor.tick(self.path, data, t)
        self.send.assert_not_called()
        monitor.tick(self.path, data, 1180)
        self.assertIn("termostato", self.send.call_args.args[2])
        monitor.tick(self.path, reading(1200), 1200)
        monitor.tick(self.path, reading(1200), 1499)
        self.assertEqual(self.send.call_count, 2)
        monitor.tick(self.path, reading(1200), 1500)
        self.assertIn("antigua", self.send.call_args.args[2])

    def test_short_outage_is_silent(self):
        monitor.tick(self.path, None, 1000)
        monitor.tick(self.path, reading(1060), 1060)
        self.send.assert_not_called()

    def test_retry_after_rejection(self):
        self.send.side_effect = [False, True, False, True]
        monitor.tick(self.path, None, 1000)
        for t in (1120, 1180, 1240):
            monitor.tick(self.path, None, t)
        self.assertEqual(self.send.call_count, 2)
        for t in (1300, 1360, 1420):
            monitor.tick(self.path, reading(t), t)
        self.assertEqual(self.send.call_count, 4)
        self.assertEqual(json.loads(self.path.read_text())["sent"], {})

    def test_cold_room_needs_continuous_readings(self):
        monitor.tick(self.path, reading(1000, 14), 1000)
        for t in range(2000, 2900, 60):
            monitor.tick(self.path, reading(t, 14), t)
        self.send.assert_not_called()
        monitor.tick(self.path, reading(2900, 14), 2900)
        self.send.assert_called_once()
        monitor.tick(self.path, None, 2960)
        monitor.tick(self.path, reading(3020, 14), 3020)
        monitor.tick(self.path, reading(3080, "--"), 3080)
        self.send.assert_called_once()
        monitor.tick(self.path, reading(3140, 15), 3140)
        self.assertEqual(self.send.call_args.args[1], "success")

    def test_heat_and_progress(self):
        for t in range(1000, 8200, 60):
            monitor.tick(self.path, reading(t), t)
        self.send.assert_not_called()
        monitor.tick(self.path, reading(8200), 8200)
        self.assertIn("2 h", self.send.call_args.args[2])
        monitor.tick(self.path, reading(8260, 20.3), 8260)
        self.assertEqual(self.send.call_args.args[1], "success")

    def test_no_heat_alarm_for_cooling_off_closed_or_outdoor(self):
        for fields in (dict(season="cooling"), dict(mode="off"), dict(outputs=[]),
                       dict(type="outdoor"), dict(tset="19°C")):
            state = {}
            for t in range(1000, 8500, 60):
                self.assertEqual(monitor.check(state, reading(t, **fields), t), {})

class DeliveryTest(unittest.TestCase):
    def test_telegram_must_confirm(self):
        with patch("monitor.subprocess.run") as run:
            for reply, expected in [(b"{}", False), (b'{"ok":false}', False),
                                    (b"not JSON", False), (b'{"ok":true}', True)]:
                run.return_value.stdout = reply
                self.assertEqual(monitor.notify("test", "info", "test"), expected)
