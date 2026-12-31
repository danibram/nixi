"""One summary per complete local week, delivered on or after Monday morning."""

import datetime as dt
from contextlib import closing
from pathlib import Path
import sqlite3


def window(today):
    monday = today - dt.timedelta(days=today.weekday())
    start = monday - dt.timedelta(days=7)
    return start, monday


def report(database, start, end):
    lo, hi = (int(dt.datetime.combine(day, dt.time()).timestamp()) for day in (start, end))
    with closing(sqlite3.connect(database.as_uri() + "?mode=ro", uri=True, timeout=3)) as db:
        stats = db.execute(
            "SELECT room, min(temperature), avg(temperature), max(temperature) FROM samples "
            "WHERE ts>=? AND ts<? AND temperature IS NOT NULL GROUP BY room ORDER BY room", (lo, hi)
        ).fetchall()
        failures = db.execute(
            "SELECT count(*) FROM events WHERE ts>=? AND ts<? AND source='server' "
            "AND text LIKE 'El termostato no responde%'", (lo, hi)
        ).fetchone()[0]
        timeline = db.execute(
            "SELECT ts, max(value) FROM metrics WHERE ts>=? AND ts<=? "
            "AND key LIKE 'Salidas%Demanda de energía' GROUP BY ts ORDER BY ts", (lo-300, hi+300)
        )
        active = starts = coverage = 0
        prev = None
        for stamp, on in timeline:
            if prev is not None and 0 < stamp - prev[0] <= 300:
                span = max(0, min(hi, stamp) - max(lo, prev[0]))
                coverage += span
                if prev[1]:
                    active += span
                if lo <= stamp < hi and on and not prev[1]:
                    starts += 1
            prev = stamp, on

    lines = [f"{start:%d/%m} al {end-dt.timedelta(days=1):%d/%m/%Y}"]
    if coverage:
        hours, minutes = divmod(round(active / 60), 60)
        noun = "arranque" if starts == 1 else "arranques"
        lines.append(f"Demanda de caldera {hours} h {minutes} min · {starts} {noun}")
        lines.append(f"Cobertura {100*coverage/(hi-lo):.1f} %")
    else:
        lines.append("Sin lecturas de demanda")
    if stats:
        lines.append("Temperatura mínima / media / máxima")
        for room, low, mean, high in stats:
            lines.append(f"Zona {room+1} · {low:.1f} / {mean:.1f} / {high:.1f} °C")
    else:
        lines.append("Sin muestras de habitaciones")
    lines.append(f"Cortes registrados por Caleon · {failures}")
    return "\n".join(lines)


def deliver(directory, database, now, notify):
    start, end = window(now.date())
    if now.weekday() != 0 or now.hour < 9:
        return True
    marker = Path(directory) / "week"
    key = start.isoformat()
    if marker.exists() and marker.read_text().strip() >= key:
        return True
    if not notify("Caleon · Semana", "info", report(Path(database), start, end)):
        return False
    tmp = marker.with_suffix(".tmp")
    tmp.write_text(key)
    tmp.replace(marker)
    return True
