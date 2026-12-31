"""Read Caleon's cached snapshot and report incident transitions through notify."""

import datetime as dt
import http.client
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

MINUTE = 60
MAX_GAP = 3 * MINUTE


def snapshot(port):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=6)
    try:
        conn.request("GET", "/api/state")
        response = conn.getresponse()
        if response.status == 200:
            data = json.load(response)
            if (isinstance(data, dict) and "updated" in data
                    and isinstance(data.get("rooms"), list)
                    and all(isinstance(r, dict) and "id" in r for r in data["rooms"])):
                return data
    except (OSError, ValueError, http.client.HTTPException):
        pass
    finally:
        conn.close()
    return None


def degrees(value):
    match = re.fullmatch(r"\s*(-?\d+(?:[.,]\d+)?)\s*(?:°C)?\s*", str(value))
    return float(match[1].replace(",", ".")) if match else None


def check(state, data, now):
    """Keep delivered incidents open until a valid reading resolves them."""
    active = dict(state.get("sent", {}))
    stamp = data.get("updated") if data else None
    if data is None:
        kind, delay, reason = "server", 120, "El servidor Caleon no responde correctamente."
    elif data.get("error") or not isinstance(stamp, int) or stamp <= 0 or not data["rooms"]:
        kind, delay, reason = "device", 180, "Caleon no consigue leer el termostato."
    elif now - stamp >= 300:
        kind, delay, reason = "stale", 0, "Caleon sigue mostrando una lectura antigua."
    else:
        state.pop("outage", None)
        active.pop("connection", None)
        return room_checks(state, data["rooms"], stamp, active)

    outage = state.setdefault("outage", {"since": now})
    if outage.get("kind") != kind:
        outage.update(kind=kind, changed=now)
    if kind == "stale":
        outage["since"] = min(stamp, outage["since"])
    if now - outage["changed"] >= delay or now - outage["since"] >= 300:
        age = (now - outage["since"]) // MINUTE
        active["connection"] = {
            "alert": f"{reason} Sin datos fiables desde hace {age} min.",
            "clear": "El servidor vuelve a recibir lecturas del termostato.",
        }
    # A missing snapshot cannot confirm that a room recovered.
    state.pop("rooms", None)
    return active


def room_checks(state, rooms, stamp, active):
    previous = state.get("rooms", {})
    current = {}
    for room in rooms:
        if room.get("type") == "outdoor":
            continue
        key = str(room["id"])
        temp = degrees(room.get("temperature"))
        if temp is None:
            continue
        name = " ".join(str(room.get("name") or f"Zona {key}").replace("`", "").split())[:64]
        last = previous.get(key, {})
        if not 0 <= stamp - last.get("ts", 0) <= MAX_GAP:
            last = {}
        record = current[key] = {"ts": stamp}
        cold, heat = "cold:" + key, "heat:" + key
        if temp < 15:
            record["cold"] = last.get("cold", stamp)
            if stamp - record["cold"] >= 15 * MINUTE:
                active[cold] = {
                    "alert": f"{name} lleva al menos 15 min por debajo de 15 °C. Ahora marca {temp:g} °C.",
                    "clear": f"{name} ha vuelto a los 15 °C o más.",
                }
        else:
            active.pop(cold, None)
        target = degrees(room.get("tset"))
        if (room.get("season") == "heating" and not room.get("vacation")
                and room.get("mode") != "off" and target is not None and temp < target
                and any(out.get("on") is True for out in room.get("outputs", []))):
            start = last.get("start", stamp)
            base = last.get("base", temp)
            if round(temp - base, 2) >= 0.3:
                start, base = stamp, temp
                active.pop(heat, None)
            record.update(start=start, base=base)
            if stamp - start >= 120 * MINUTE:
                active[heat] = {
                    "alert": (f"{name} lleva 2 h calentando sin subir 0,3 °C. "
                              f"Marca {temp:g} °C y el objetivo es {target:g} °C."),
                    "clear": f"Ha terminado el aviso de calefacción sin subida de temperatura en {name}.",
                }
        else:
            active.pop(heat, None)
    state["rooms"] = current
    return active


def notify(title, severity, message):
    try:
        result = subprocess.run(
            ["/run/current-system/sw/bin/notify", "-t", title, "-s", severity, "-m", message],
            capture_output=True, timeout=20, check=True,
        )
        return json.loads(result.stdout).get("ok") is True
    except (OSError, subprocess.SubprocessError, ValueError, AttributeError):
        return False


def tick(path, data, now):
    state = json.loads(path.read_text()) if path.exists() else {}
    sent = state.get("sent", {})
    active = check(state, data, now)
    opened = [msg["alert"] for key, msg in active.items() if key not in sent]
    cleared = [msg["clear"] for key, msg in sent.items() if key not in active]
    delivered = True
    if opened or cleared:
        lines = opened + cleared
        title = "Caleon" if opened else "Caleon · Aviso resuelto"
        severity = "error" if "connection" in active else "warning" if opened else "success"
        delivered = notify(title, severity, "\n".join(lines))
        if delivered:
            state["sent"] = active
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state))
    tmp.replace(path)
    return delivered


if __name__ == "__main__":
    data = snapshot(int(sys.argv[1]))
    now = int(time.time())
    if sys.argv[2:] == ["--test"]:
        if not data or data.get("error") or not data.get("updated") or now - data["updated"] >= 300:
            sys.exit("No fresh Caleon reading for the test")
        ok = notify("Caleon · Prueba", "info",
                    f"Prueba de alertas de Telegram. El termostato responde. "
                    f"Caleon lee {len(data['rooms'])} habitaciones.")
    else:
        ok = tick(Path(os.environ["STATE_DIRECTORY"]) / "state.json", data, now)
        if ok and len(sys.argv) == 3:
            from weekly import deliver
            ok = deliver(os.environ["STATE_DIRECTORY"], sys.argv[2], dt.datetime.now(), notify)
    if not ok:
        sys.exit("Telegram did not confirm delivery")
