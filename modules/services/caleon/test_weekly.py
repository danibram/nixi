import datetime as dt
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import Mock

import weekly


class WeeklyTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.file = self.root / "example.db"
        self.now = dt.datetime(2026, 3, 30, 9)
        self.start, self.end = weekly.window(self.now.date())
        self.db = sqlite3.connect(self.file)
        self.addCleanup(self.db.close)
        self.db.executescript("""
          CREATE TABLE samples(ts,room,temperature);
          CREATE TABLE metrics(ts,key,value);
          CREATE TABLE events(ts,source,text);
        """)

    def test_intervals_and_gaps(self):
        lo = int(dt.datetime(2026, 3, 23).timestamp())
        hi = int(dt.datetime(2026, 3, 30).timestamp())
        self.db.executemany("INSERT INTO metrics VALUES (?, 'Salidas · J Demanda de energía',?)",
            [(lo-60,1),(lo+60,0),(lo+120,1),(lo+180,0),(hi-120,1),(hi,0),(hi+60,1)])
        self.db.executemany("INSERT INTO samples VALUES (?,0,?)",[(lo,18),(lo+60,22),(hi,30)])
        self.db.execute("INSERT INTO events VALUES (?, 'server', 'El termostato no responde')",(lo,))
        self.db.commit()
        message = weekly.report(self.file, self.start, self.end)
        self.assertIn("0 h 4 min · 1 arranque", message)
        self.assertIn("18.0 / 20.0 / 22.0", message)
        self.assertIn("Caleon · 1", message)

    def test_schedule_retry_and_restart(self):
        send = Mock(side_effect=[False, True])
        def run(hour):
            return weekly.deliver(self.root, self.file, self.now.replace(hour=hour), send)
        self.assertTrue(run(8))
        send.assert_not_called()
        self.assertFalse(run(9))
        self.assertTrue(run(10))
        self.assertTrue(run(11))
        self.assertEqual(send.call_count, 2)
        self.assertIn("Sin lecturas", send.call_args.args[2])
