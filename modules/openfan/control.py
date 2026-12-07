#!/usr/bin/env python3
"""OpenFan thermal control loop.

Reads JSON config from $OPENFAN_CONFIG, polls temperatures from HDDs
(without waking sleeping disks) and from hwmon sensors, computes per-group
PWM through piecewise-linear curves with asymmetric hysteresis, pushes
values to the OpenFan HTTP API, and writes Prometheus textfile metrics.

Designed to be invoked as a systemd oneshot every `interval` seconds. All
state (last temps, last applied PWM, last successful API touch) lives in
$STATE_DIR/state.json so each tick is independent of the previous process.
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import subprocess
import sys
import time
from typing import Optional

import requests

# --- config loading -------------------------------------------------------

CONFIG_PATH = os.environ["OPENFAN_CONFIG"]
with open(CONFIG_PATH) as fh:
    CFG = json.load(fh)

API = CFG["apiUrl"].rstrip("/")
FLOOR = int(CFG["floorPwm"])
CACHE_TTL = int(CFG["cacheTtlSec"])
HYST_UP = int(CFG["hysteresisUp"])
HYST_DOWN = int(CFG["hysteresisDown"])
WATCHDOG = int(CFG["watchdogSec"])
HDDS: list[str] = CFG["hdds"]
GROUPS: dict[str, dict] = CFG["fanGroups"]
CURVES: dict[str, list[list[float]]] = CFG["curves"]
HWMON_SOURCES: dict[str, list[str]] = CFG["hwmonSources"]
TEXTFILE_DIR = pathlib.Path(CFG["textfileDir"])
STATE_DIR = pathlib.Path(CFG["stateDir"])
STATE_FILE = STATE_DIR / "state.json"

# --- state ----------------------------------------------------------------

def load_state() -> dict:
    try:
        return json.loads(STATE_FILE.read_text())
    except (FileNotFoundError, json.JSONDecodeError):
        return {}

def save_state(state: dict) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    tmp = STATE_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(state))
    tmp.replace(STATE_FILE)

# --- HDD temperature reading ---------------------------------------------

def hdd_is_sleeping(dev: str) -> bool:
    """True if `hdparm -C` reports standby/sleeping. Does NOT wake the disk."""
    try:
        out = subprocess.run(
            ["hdparm", "-C", dev],
            capture_output=True, text=True, timeout=5, check=False,
        ).stdout
    except subprocess.TimeoutExpired:
        return False  # if we can't tell, assume awake and read normally
    m = re.search(r"drive state is:\s*(\S+)", out)
    return bool(m) and m.group(1).lower() in {"standby", "sleeping"}

def hdd_temp(dev: str) -> Optional[float]:
    """Read temp via smartctl. Uses `-n standby` so a sleeping disk is a no-op."""
    try:
        proc = subprocess.run(
            ["smartctl", "-n", "standby", "-A", "-j", dev],
            capture_output=True, text=True, timeout=10, check=False,
        )
    except subprocess.TimeoutExpired:
        return None
    # Exit code 2 with -n standby means "device is in standby, did nothing".
    if proc.returncode == 2 or not proc.stdout:
        return None
    try:
        data = json.loads(proc.stdout)
    except json.JSONDecodeError:
        return None
    t = (data.get("temperature") or {}).get("current")
    return float(t) if t is not None else None

def collect_hdd_temps(state: dict) -> tuple[Optional[float], dict]:
    """Return (hottest active HDD temp or cached, per-device dict for metrics)."""
    now = time.time()
    cache = state.setdefault("hdd_cache", {})
    per_device: dict[str, dict] = {}
    candidates: list[float] = []

    for dev in HDDS:
        sleeping = hdd_is_sleeping(dev)
        t: Optional[float] = None
        source = "none"
        if not sleeping:
            t = hdd_temp(dev)
            if t is not None:
                cache[dev] = {"temp": t, "ts": now}
                source = "live"
        if t is None:
            entry = cache.get(dev)
            if entry and (now - entry["ts"]) <= CACHE_TTL:
                t = entry["temp"]
                source = "cache"
        per_device[dev] = {"temp": t, "sleeping": sleeping, "source": source}
        if t is not None:
            candidates.append(t)

    return (max(candidates) if candidates else None), per_device

# --- hwmon sensor reading -------------------------------------------------

HWMON_ROOT = pathlib.Path("/sys/class/hwmon")

def hwmon_devices_by_name() -> dict[str, list[pathlib.Path]]:
    result: dict[str, list[pathlib.Path]] = {}
    if not HWMON_ROOT.exists():
        return result
    for hw in HWMON_ROOT.iterdir():
        name_file = hw / "name"
        if not name_file.exists():
            continue
        name = name_file.read_text().strip()
        result.setdefault(name, []).append(hw)
    return result

def hottest_temp(hwmon_dir: pathlib.Path) -> Optional[float]:
    hottest: Optional[float] = None
    for entry in hwmon_dir.glob("temp*_input"):
        try:
            raw = int(entry.read_text().strip())
        except (OSError, ValueError):
            continue
        c = raw / 1000.0
        if 0 < c < 150 and (hottest is None or c > hottest):
            hottest = c
    return hottest

def read_hwmon_source(source: str, devices: dict[str, list[pathlib.Path]]) -> Optional[float]:
    for candidate in HWMON_SOURCES.get(source, []):
        # exact name match first, then substring (e.g. "nvme" matches "nvme0")
        for name, dirs in devices.items():
            if name == candidate or candidate in name:
                vals = [hottest_temp(d) for d in dirs]
                vals = [v for v in vals if v is not None]
                if vals:
                    return max(vals)
    return None

# --- curve + hysteresis ---------------------------------------------------

def lerp(curve: list[list[float]], t: float) -> int:
    """Piecewise-linear interpolation. Curve must be sorted by tempC asc."""
    if not curve:
        return 0
    if t <= curve[0][0]:
        return int(curve[0][1])
    if t >= curve[-1][0]:
        return int(curve[-1][1])
    for (t0, p0), (t1, p1) in zip(curve, curve[1:]):
        if t0 <= t <= t1:
            frac = (t - t0) / (t1 - t0) if t1 != t0 else 0
            return int(round(p0 + frac * (p1 - p0)))
    return int(curve[-1][1])

def apply_hysteresis(prev: Optional[int], new: int) -> int:
    if prev is None:
        return new
    if new > prev and (new - prev) < HYST_UP:
        return prev
    if new < prev and (prev - new) < HYST_DOWN:
        return prev
    return new

# --- OpenFan API ----------------------------------------------------------

def api_set(channel: int, pwm: int) -> bool:
    """Set channel PWM (0-100). Returns True on success."""
    pwm = max(0, min(100, int(pwm)))
    try:
        r = requests.get(
            f"{API}/api/v0/fan/{channel}/set",
            params={"value": pwm},
            timeout=5,
        )
        return r.status_code < 400
    except requests.RequestException:
        return False

def api_status() -> dict:
    """Snapshot all fans for metrics. OpenFan returns {status, message, data:
    {channel: rpm}}. Empty dict on failure."""
    try:
        r = requests.get(f"{API}/api/v0/fan/status", timeout=5)
        if r.status_code < 400:
            return r.json()
    except (requests.RequestException, json.JSONDecodeError):
        pass
    return {}

# --- metrics --------------------------------------------------------------

def write_metrics(temps: dict, group_targets: dict, per_hdd: dict, api_snapshot: dict) -> None:
    if not str(TEXTFILE_DIR):
        return
    lines = [
        "# HELP openfan_input_temp_celsius Temperature input by source",
        "# TYPE openfan_input_temp_celsius gauge",
    ]
    for src, t in temps.items():
        if t is not None:
            lines.append(f'openfan_input_temp_celsius{{source="{src}"}} {t:.2f}')

    lines += [
        "# HELP openfan_hdd_temp_celsius Per-HDD temperature (live or cached)",
        "# TYPE openfan_hdd_temp_celsius gauge",
        "# HELP openfan_hdd_sleeping Per-HDD sleep state (1=standby)",
        "# TYPE openfan_hdd_sleeping gauge",
    ]
    for dev, info in per_hdd.items():
        label = os.path.basename(dev)
        if info["temp"] is not None:
            lines.append(
                f'openfan_hdd_temp_celsius{{device="{label}",source="{info["source"]}"}} {info["temp"]:.2f}'
            )
        lines.append(f'openfan_hdd_sleeping{{device="{label}"}} {int(info["sleeping"])}')

    lines += [
        "# HELP openfan_group_pwm_target Group target PWM% after curve + hysteresis",
        "# TYPE openfan_group_pwm_target gauge",
    ]
    for group, pwm in group_targets.items():
        lines.append(f'openfan_group_pwm_target{{group="{group}"}} {pwm}')

    # OpenFan /api/v0/fan/status → {status, message, data: {channel: rpm}}.
    if isinstance(api_snapshot, dict) and api_snapshot.get("status") == "ok":
        data = api_snapshot.get("data") or {}
        if isinstance(data, dict) and data:
            lines += [
                "# HELP openfan_fan_rpm Measured RPM per channel",
                "# TYPE openfan_fan_rpm gauge",
            ]
            for ch, rpm in data.items():
                try:
                    lines.append(f'openfan_fan_rpm{{channel="{int(ch)}"}} {int(rpm)}')
                except (TypeError, ValueError):
                    continue

    out = TEXTFILE_DIR / "openfan.prom"
    tmp = out.with_suffix(".prom.tmp")
    tmp.write_text("\n".join(lines) + "\n")
    tmp.replace(out)

# --- main tick ------------------------------------------------------------

def main() -> int:
    state = load_state()
    now = time.time()

    # Watchdog: if we have not pushed a successful update in WATCHDOG seconds,
    # force every group to 100% this tick before resuming normal control.
    last_ok = state.get("last_successful_push", 0)
    watchdog_tripped = (last_ok > 0) and ((now - last_ok) > WATCHDOG)

    hwmon = hwmon_devices_by_name()
    hdd_temp_max, per_hdd = collect_hdd_temps(state)
    temps = {
        "hdd":  hdd_temp_max,
        "cpu":  read_hwmon_source("cpu", hwmon),
        "mb":   read_hwmon_source("mb", hwmon),
        "nvme": read_hwmon_source("nvme", hwmon),
    }

    prev_group_pwm: dict[str, int] = state.get("group_pwm", {})
    new_group_pwm: dict[str, int] = {}
    any_push_ok = False

    for group, spec in GROUPS.items():
        if watchdog_tripped:
            target = 100
        else:
            contribs = [
                lerp(CURVES[src], temps[src])
                for src in spec["sources"]
                if src in CURVES and temps.get(src) is not None
            ]
            curve_max = max(contribs) if contribs else 0
            raw_target = max(curve_max, FLOOR)
            target = apply_hysteresis(prev_group_pwm.get(group), raw_target)

        new_group_pwm[group] = target

        for ch in spec["channels"]:
            if api_set(int(ch), target):
                any_push_ok = True

    if any_push_ok:
        state["last_successful_push"] = now

    state["group_pwm"] = new_group_pwm
    save_state(state)

    if CFG.get("metrics", True) is not False:
        write_metrics(temps, new_group_pwm, per_hdd, api_status())

    # Surface the decision in the journal — single line, easy to grep.
    print(
        f"openfan tick temps={ {k: (round(v,1) if v is not None else None) for k,v in temps.items()} } "
        f"groups={new_group_pwm} watchdog={watchdog_tripped} pushed={any_push_ok}"
    )
    return 0

if __name__ == "__main__":
    sys.exit(main())
