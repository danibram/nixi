import concurrent.futures
import http.client
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import time

APP = "konae-check-5ae999.konae.app"
HEALTH = "/_konae/health?probe=konae-scarif"
CLINIC = "kamynando.konae.app"
# Hourly S3 copies finish about 70 minutes after the previous cut.
COPY_MAX_AGE_MS = 90 * 60 * 1000
LABELS = {
    "clinic": "Kamynando no muestra la pantalla de acceso",
    "session": "Falló la prueba de sesión y consulta privada",
    "save": "No se pudo confirmar el guardado de prueba",
    "health": "Konae no responde",
    "directory": "Sin copia local completa desde hace más de 90 minutos",
    "s3": "Sin copia completa en S3 desde hace más de 90 minutos",
    "silence": "Sin señal de la sonda externa durante 90 segundos",
    "access": "Kamynando devolvió un error de servidor",
    "google": "Falló el regreso de Google a Kamynando",
    "writer": "Konae perdió el permiso de escritura",
    "logs": "Faltan registros de Konae",
}


def save(path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data))
    tmp.replace(path)


def request(host, path, body=None, cookie=None):
    connection = http.client.HTTPSConnection(host, timeout=5)
    headers = {"User-Agent": "Konae-Monitor/1", "Cache-Control": "no-cache"}
    if cookie:
        headers["Cookie"] = cookie
    if body is not None:
        headers.update({"Content-Type": "application/json", "Sec-Fetch-Site": "same-origin"})
    try:
        connection.request("POST" if body is not None else "GET", path,
                           json.dumps(body) if body is not None else None, headers)
        response = connection.getresponse()
        data = response.read(150000)
        if response.status != 200:
            raise ValueError("unexpected status")
        return data, response.getheader("Set-Cookie", "").split(";")[0]
    finally:
        connection.close()


def rpc(cookie, name, args):
    data, _ = request(APP, "/_konae/mcp", {
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": {"name": name, "arguments": args}}, cookie)
    return json.loads(data)["result"]["structuredContent"]["result"]


def action(cookie, name, **args):
    return rpc(cookie, "actions_invoke", {"name": "probe." + name, "input": args})


def check_private(path, account, now):
    state = json.loads(path.read_text()) if path.exists() else {}
    try:
        due = now - state.get("login", 0) >= 300
        if due or not state.get("cookie"):
            data, cookie = request(APP, "/_konae/auth/login", account)
            user = json.loads(data)["result"]["user"]["userId"]
            if not cookie or not user or state.get("user", user) != user:
                raise ValueError("unexpected identity")
            state.update(user=user, login=now, cookie=cookie)
            save(path, state)
        cookie = state["cookie"]
        if rpc(cookie, "auth_session", {})["userId"] != state["user"]:
            raise ValueError("session")
        rows = action(cookie, "read")
    except Exception:
        state.pop("cookie", None)
        save(path, state)
        return {"session": False}
    try:
        if state.get("pending") and rows == [{"marker": state["pending"]}]:
            state.update(marker=state.pop("pending"), written=now)
            save(path, state)
        expected = [{"marker": state["marker"]}] if state.get("marker") else []
        if rows != expected:
            return {"session": False, "save": False}
        if state.get("pending") or now - state.get("written", 0) >= 300:
            marker = state.setdefault("pending", secrets.token_hex(16))
            save(path, state)
            action(cookie, "tick", marker=marker)
            if action(cookie, "read") != [{"marker": marker}]:
                raise ValueError("unconfirmed")
            state.update(marker=state.pop("pending"), written=now)
            save(path, state)
        return {"session": True, "save": True}
    except Exception:
        return {"session": True, "save": False}


def public(now):
    try:
        report = json.loads(request("app.konae.es", HEALTH)[0])
        targets = {row["kind"]: row for row in report["copies"]["targets"]}
        checks = {"health": report["ok"] is True}
        # With one folder per app, restore points take the place of the copies in S3.
        rows = {"directory": targets.get("directory", {}),
                "s3": targets.get("points") or targets.get("s3", {})}
        for key, row in rows.items():
            checks[key] = bool(row.get("lastSuccessAt") and
                               0 <= now*1000 - (row.get("lastCutAt") or 0) <= COPY_MAX_AGE_MS)
        return checks
    except Exception:
        return {"health": False}


def clinic():
    try:
        return {"clinic": b"<title>Sign in" in request(CLINIC, "/dashboard")[0]}
    except Exception:
        return {"clinic": False}


def logs(state, now):
    after = state.get("last", now - 60)
    heartbeat = state.get("heartbeat", now)
    checks = {"logs": True, "access": True, "google": True, "writer": True}
    try:
        for host in ("app.konae.es", "*.konae.app"):
            with Path("/var/log/caddy", host + ".log").open("rb") as stream:
                start = max(0, stream.seek(0, 2) - 2000000)
                stream.seek(start)
                if start:
                    stream.readline()
                for line in stream:
                    row = json.loads(line)
                    req = row["request"]
                    when = row["ts"]
                    if req["host"] == "app.konae.es" and req["uri"] == HEALTH:
                        heartbeat = max(heartbeat if "heartbeat" in state else 0, when)
                        state["heartbeat"] = heartbeat
                    if when <= after or req["host"] != CLINIC:
                        continue
                    if req["uri"].split("?")[0] == "/_konae/auth/google/callback" and row["status"] >= 400:
                        checks["google"] = False
                    if row["status"] >= 500:
                        checks["access"] = False
        output = subprocess.check_output(
            ["journalctl", "--no-pager", "-q", "-u", "podman-konae.service", "--since", "@" + str(int(after)),
             "-n", "500", "-o", "cat"], timeout=4).lower()
        checks["writer"] = not any(word in output for word in (b"writer lease was replaced", b"writer has been replaced",
                                                               b"writer lease expired", b"writer is fenced"))
        if "writer" in state.get("sent", []):
            checks["writer"] &= subprocess.run(
                ["curl", "-fs", "--max-time", "3", "-o", "/dev/null", "http://127.0.0.1:8787/_konae/health"]
            ).returncode == 0
    except Exception:
        checks["logs"] = False
    if checks["logs"]:
        state.update(last=now, heartbeat=heartbeat)
    checks["silence"] = now - heartbeat < 90
    return checks


def notify(lines, failed):
    try:
        response = subprocess.run(
            ["/run/current-system/sw/bin/notify", "-t", "Konae", "-s", "error" if failed else "success",
             "-m", "\n".join(lines)], capture_output=True, timeout=7, check=True)
        return json.loads(response.stdout).get("ok") is True
    except Exception:
        return False


def tick(state, checks, send):
    counters = state.setdefault("count", {})
    previous = set(state.get("sent", []))
    active = set(state.get("pending", previous))
    for name, ok in checks.items():
        count = counters.get(name, 0)
        if ok:
            counters[name] = min(3, max(0, count) + 1)
            if counters[name] >= 3:
                active.discard(name)
        else:
            counters[name] = max(-2, min(0, count) - 1)
            if counters[name] <= -2 or name in {"access", "google", "writer", "silence"}:
                active.add(name)
    opened = active - previous
    lines = [LABELS[name] for name in sorted(opened)]
    lines.extend("Aviso cerrado. " + LABELS[name] for name in sorted(previous - active))
    if lines and not send(lines, bool(opened)):
        state["pending"] = sorted(active)
        return False
    state.pop("pending", None)
    state["sent"] = sorted(active)
    return True


def main():
    directory = Path(os.environ["STATE_DIRECTORY"])
    path = directory / "status.json"
    state = json.loads(path.read_text()) if path.exists() else {}
    now = time.time()
    if sys.argv[1] == "external":
        account = json.loads((Path(os.environ["CREDENTIALS_DIRECTORY"]) / "account").read_text())
        with concurrent.futures.ThreadPoolExecutor(3) as pool:
            health = pool.submit(public, now)
            page = pool.submit(clinic)
            checks = check_private(directory / "session.json", account, now)
            checks.update(health.result())
            checks.update(page.result())
    else:
        checks = logs(state, now)
    print(json.dumps(checks), flush=True)
    delivered = tick(state, checks, notify)
    save(path, state)
    return int(not delivered)


if __name__ == "__main__":
    sys.exit(main())

