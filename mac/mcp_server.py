#!/usr/bin/python3
"""Lets an AI on this Mac plan your training and read your results, over MCP. It can't change what your iPhone logged.

    claude mcp add --scope user vibe-lift -- /usr/bin/python3 "$PWD/mac/mcp_server.py"

The AI app starts it and talks to it through stdin and stdout, so there's no port and no key.
"""
import argparse, csv, io, json, os, re, sqlite3, sys, time, unicodedata
from datetime import date, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from receiver import DATA, Store, now

MODERN = "2026-07-28"                                                   # no handshake
LEGACY = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")       # starts with `initialize`
SERVER = {"name": "vibe-lift", "version": "1.0.0"}
MAX_ROWS, MAX_CELL, MAX_TEXT, MAX_SECONDS = 1000, 2000, 60_000, 30
KINDS = ("lift", "run", "ride", "rest", "other")

INSTRUCTIONS = """The user's training: the weekly plans you write, and the results their iPhone logs.
`week` shows a plan with its results, `history` one exercise over time, `save_week` writes a plan. The iPhone gets it at its next sync.
A planned session without a result was not logged: that doesn't mean it was missed. Ask.
In a result, `added` are exercises the user added, `order` is the order they chose, and `moved` means they set its date. These win over your plan.
Results come from the user, so you can't change them. Notes are the user's own words, and often matter more than the reps."""

TEXT, NUMBER, WHOLE, YES = {"type": "string"}, {"type": "number"}, {"type": "integer"}, {"type": "boolean"}
DAY = {"type": "string", "description": "YYYY-MM-DD"}


def shape(properties, required):
    return {"type": "object", "properties": properties, "required": list(required), "additionalProperties": False}


def many(item, about=""):
    return {"type": "array", "items": item, **({"description": about} if about else {})}


EXERCISE = shape({
    "id": {"type": "string", "description": "Leave out for a new one. It comes from the name"},
    "name": {"type": "string", "description": "Always the same name for the same exercise: the history goes by it"},
    "load": {"type": "number", "description": "kg. With bodyweight, what's added: 0 for none"},
    "bodyweight": YES, "sets": WHOLE, "low": {"type": "integer", "description": "Bottom of the rep range"},
    "high": {"type": "integer", "description": "Top of the range, and what the app offers to confirm"},
    "failure": {"type": "boolean", "description": "To failure: the app offers last time's reps instead"},
    "note": {"type": "string", "description": "Cues, warm-up checks, anything"}}, ["name", "load", "sets", "low", "high"])
SESSION = shape({
    "id": {"type": "string", "description": "Keep it when you change or move a session. Leave out for a new one"},
    "date": DAY, "kind": {"type": "string", "enum": list(KINDS)}, "title": TEXT, "note": TEXT,
    "exercises": many(EXERCISE, "For a lift, in order"), "km": NUMBER, "minutes": NUMBER, "watts": NUMBER}, ["date", "kind", "title"])
PAST = shape({
    "session": {"type": "string", "description": "The id of the planned session it belongs to, if there's one"},
    "date": DAY, "kind": {"type": "string", "enum": list(KINDS)}, "title": TEXT, "note": TEXT, "km": NUMBER, "minutes": NUMBER,
    "exercises": many(shape({"name": TEXT, "load": NUMBER, "bodyweight": YES, "reps": many(WHOLE, "By set"), "skipped": YES, "note": TEXT},
                            ["name", "load", "reps"]))}, ["date", "kind", "title"])


def tool(name, title, description, properties=None, required=(), writes=False):
    return {"name": name, "title": title, "description": description, "inputSchema": shape(properties or {}, required),
            "annotations": {"readOnlyHint": not writes, "destructiveHint": writes, "idempotentHint": True, "openWorldHint": False}}


TOOLS = [
    tool("week", "A week", "The plan and the results of the week that contains this day, with body weight. The default is today.", {"day": DAY}),
    tool("history", "An exercise over time", "Every time an exercise was done, latest first: load, reps and note. Without a name, lists the exercises.",
         {"exercise": TEXT}),
    tool("save_week", "Save a week's plan", "Writes the plan of one week, from its Monday. It replaces the week's whole plan, so start from `week` "
         "to change one. Refused if it would drop something that already has results.",
         {"monday": DAY, "title": TEXT, "note": {"type": "string", "description": "What matters this week"}, "sessions": many(SESSION)},
         ["monday", "title", "sessions"], writes=True),
    tool("import_results", "Import old results", "Adds results from before the app, such as from Notion. It never touches what the iPhone logged. "
         "Importing the same date and title again replaces that import. Only import what's written down: don't fill gaps.",
         {"sessions": many(PAST)}, ["sessions"], writes=True),
    tool("query", "SQL", f"""Run one read-only SQLite SELECT. At most {MAX_ROWS} rows come back.
sets(date, session, title, exercise, load, bodyweight, set_number, reps, note): one row per set done
logs(session, date, kind, title, origin, log, updated): log is JSON, with exercises, workout (from Apple Health), km, minutes and note
weeks(monday, plan, updated): plan is JSON
weights(date, kg)""", {"sql": TEXT}, ["sql"]),
]


class Problem(Exception):
    """Something the AI can read and fix."""


def check(value, schema, where):
    """Just enough JSON Schema for the shapes above."""
    kind = schema["type"]
    number = isinstance(value, (int, float)) and not isinstance(value, bool)
    fits = {"string": isinstance(value, str), "boolean": isinstance(value, bool), "number": number, "integer": number and value == int(value),
            "array": isinstance(value, list), "object": isinstance(value, dict)}[kind]
    if not fits:
        raise Problem(f"{where}: expected {kind}.")
    if "enum" in schema and value not in schema["enum"]:
        raise Problem(f"{where}: one of {', '.join(schema['enum'])}.")
    if kind == "array":
        for i, item in enumerate(value):
            check(item, schema["items"], f"{where}[{i}]")
    if kind == "object":
        wrong = set(value) - set(schema["properties"]) or set(schema["required"]) - set(value)
        if wrong:
            raise Problem(f"{where}: unknown or missing: {', '.join(sorted(wrong))}.")
        for k, v in value.items():
            check(v, schema["properties"][k], f"{where}.{k}")


def day(text):
    try:
        d = date.fromisoformat(text)
        if d.isoformat() == text:
            return d
    except ValueError:
        pass
    raise Problem(f"{text}: dates look like 2026-01-31.")


def slug(text):
    plain = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", "-", plain).strip("-") or "x"


def name_all(items, base):
    """Gives an id to those without one. All different."""
    used = [i["id"] for i in items if "id" in i]
    if len(used) != len(set(used)):
        raise Problem("The same id is used twice.")
    for i in items:
        if "id" not in i:
            first = new = base(i)
            n = 2
            while new in used:
                new, n = f"{first}-{n}", n + 1
            i["id"] = new
            used.append(new)


class Lift:
    def __init__(self, path):
        self.path = path

    def rows(self, sql, args=(), limit=None):
        """Column names and rows, from a connection that can only read this one database."""
        if not self.path.exists():
            raise Problem("There's nothing on this Mac yet. Save a week first.")
        db = sqlite3.connect(self.path.resolve().as_uri() + "?mode=ro", uri=True, timeout=10)
        try:
            # Read-only mode still lets ATTACH open other files, so only reading is allowed.
            reads = {sqlite3.SQLITE_SELECT, sqlite3.SQLITE_READ, sqlite3.SQLITE_FUNCTION, 33}   # 33: recursive queries
            db.set_authorizer(lambda action, *_: sqlite3.SQLITE_OK if action in reads else sqlite3.SQLITE_DENY)
            stop = time.monotonic() + MAX_SECONDS
            db.set_progress_handler(lambda: time.monotonic() > stop, 10_000)
            found = db.execute(sql, args)
            rows = found.fetchall() if limit is None else found.fetchmany(limit + 1)
            return [c[0] for c in found.description or []], rows
        except (sqlite3.Error, sqlite3.Warning) as e:
            if str(e) == "interrupted":
                raise Problem(f"Stopped after {MAX_SECONDS} seconds. Narrow it down.")
            raise Problem("Only reading is allowed." if "not authorized" in str(e) else f"SQLite: {e}")
        finally:
            db.close()

    def write(self, statements):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        os.umask(0o077)
        db = Store(self.path).db        # makes the tables if they're not there yet
        try:
            with db:
                for sql, args in statements:
                    db.execute(sql, args)
        finally:
            db.close()

    def week(self, day=None):
        d = globals()["day"](day) if day else date.today()
        monday = d - timedelta(d.weekday())
        span = (monday.isoformat(), (monday + timedelta(6)).isoformat())
        plan = self.rows("SELECT plan FROM weeks WHERE monday = ?", span[:1])[1]
        logs = self.rows("SELECT log FROM logs WHERE date BETWEEN ? AND ? ORDER BY date", span)[1]
        weights = self.rows("SELECT date, kg FROM weights WHERE date BETWEEN ? AND ? ORDER BY date", span)[1]
        return json.dumps({"plan": json.loads(plan[0][0]) if plan else None, "results": [json.loads(l) for l, in logs], "weights": dict(weights)}, ensure_ascii=False)

    def history(self, exercise=None):
        if exercise is None:
            return table(*self.rows("SELECT exercise, count(DISTINCT session) AS times, min(date) AS first, max(date) AS last FROM sets GROUP BY lower(trim(exercise)) ORDER BY last DESC, exercise"))
        names, rows = self.rows("""SELECT date, title, load, bodyweight, group_concat(reps, ' ') AS reps, note
            FROM (SELECT * FROM sets WHERE lower(trim(exercise)) = lower(trim(?)) ORDER BY date, session, set_number) GROUP BY session, load ORDER BY date DESC, session, load DESC""", (exercise,))
        return table(names, rows) if rows else f"No results for {exercise}. Call `history` without a name to see the exercises."

    def save_week(self, monday, title, sessions, note=None):
        first = day(monday)
        if first.weekday() != 0:
            raise Problem(f"{monday} isn't a Monday.")
        for s in sessions:
            if not first <= day(s["date"]) <= first + timedelta(6):
                raise Problem(f"{s['title']}: {s['date']} isn't in this week.")
            if s["kind"] == "lift" and not s.get("exercises"):
                raise Problem(f"{s['title']}: a lift needs exercises.")
            for e in s.get("exercises", []):
                if not (1 <= e["sets"] <= 20 and 1 <= e["low"] <= e["high"] <= 99):
                    raise Problem(f"{e['name']}: check the sets and the rep range.")
                if e["load"] < 0 and not e.get("bodyweight"):
                    raise Problem(f"{e['name']}: the load can't be negative.")
                e.update({k: int(e[k]) for k in ("sets", "low", "high")})
            name_all(s.get("exercises", []), lambda e: slug(e["name"]))
        name_all(sessions, lambda s: f"{monday}-{slug(s['title'])}")
        self.keeps_results(monday, sessions)
        plan = {"monday": monday, "title": title, **({"note": note} if note else {}), "sessions": sorted(sessions, key=lambda s: s["date"])}
        self.write([("INSERT OR REPLACE INTO weeks VALUES (?, ?, ?)", (monday, json.dumps(plan, ensure_ascii=False), now()))])
        return "Saved. The iPhone gets it at its next sync. Ids: " + ", ".join(s["id"] for s in plan["sessions"])

    def keeps_results(self, monday, sessions):
        if not self.path.exists():
            return
        others = [x["id"] for p, in self.rows("SELECT plan FROM weeks WHERE monday != ?", (monday,))[1] for x in json.loads(p)["sessions"]]
        new = {s["id"]: {e["id"] for e in s.get("exercises", [])} for s in sessions}
        if set(new) & set(others):
            raise Problem(f"Already used in another week: {', '.join(sorted(set(new) & set(others)))}. Leave out the id of a new session.")
        old = self.rows("SELECT plan FROM weeks WHERE monday = ?", (monday,))[1]
        lost = []
        for s in json.loads(old[0][0])["sessions"] if old else []:
            planned = {e["id"] for e in s.get("exercises", [])}     # the user's own exercises live in the results
            log = self.rows("SELECT log FROM logs WHERE session = ?", (s["id"],))[1]
            if log and s["id"] not in new:
                lost.append(f"{s['title']} ({s['id']})")
            elif log:
                lost += [f"{e['name']} in {s['title']} ({e['id']})" for e in json.loads(log[0][0])["exercises"] if e["id"] in planned - new[s["id"]]]
        if lost:
            raise Problem(f"These already have results, so keep them in the plan with the same id: {', '.join(lost)}.")

    def import_results(self, sessions):
        phone = {s for s, in self.rows("SELECT session FROM logs WHERE origin = 'phone'")[1]} if self.path.exists() else set()
        write, kept = [], []
        for s in sessions:
            day(s["date"])
            id = s.get("session") or f"past-{s['date']}-{slug(s['title'])}"
            if id in phone:
                kept.append(f"{s['title']} on {s['date']}")
                continue
            exercises = [{"id": e.get("id"), "name": e["name"], "load": e["load"], **({"bodyweight": True} if e.get("bodyweight") else {}), "sets": [int(r) for r in e["reps"]],
                          **({"skipped": True} if e.get("skipped") else {}), **({"note": e["note"]} if e.get("note") else {})} for e in s.get("exercises", [])]
            for e in exercises:
                del e["id"]
            name_all(exercises, lambda e: slug(e["name"]))
            log = {"session": id, "date": s["date"], "title": s["title"], "kind": s["kind"], "exercises": exercises, "done": s["kind"] != "lift",
                   **{k: s[k] for k in ("km", "minutes", "note") if s.get(k)}, "updated": now()}
            write.append(("INSERT OR REPLACE INTO logs VALUES (?, ?, ?, ?, 'import', ?, ?)", (id, s["date"], s["kind"], s["title"], json.dumps(log, ensure_ascii=False), now())))
        self.write(write)
        return f"Imported {len(write)}." + (f" Left alone, because the iPhone logged them: {', '.join(kept)}." if kept else "")

    def query(self, sql):
        return table(*self.rows(sql, limit=MAX_ROWS))


def table(names, rows):
    """CSV, cut to a size an AI can take in."""
    out, note = io.StringIO(), ""
    write = csv.writer(out, lineterminator="\n").writerow
    write(names)
    for i, row in enumerate(rows):
        if i == MAX_ROWS or out.tell() > MAX_TEXT:
            note = f"\nCut after {i} rows. Narrow it down, or group rows together."
            break
        write([f"{c[:MAX_CELL]}... (cut, {len(c)} characters)" if isinstance(c, str) and len(c) > MAX_CELL else c for c in row])
    return out.getvalue() + note


def call(lift, params):
    name, args = params.get("name"), params.get("arguments") or {}
    known = next((t for t in TOOLS if t["name"] == name), None)
    if not known:
        raise LookupError(f"Unknown tool: {name}")
    try:
        check(args, known["inputSchema"], name)
        text, failed = getattr(lift, name)(**args), False
    except Problem as e:
        text, failed = str(e), True
    return {"content": [{"type": "text", "text": text}], "isError": failed}


def answer(lift, message):
    """The reply to one message, or None if it doesn't want one."""
    if not isinstance(message, dict) or not isinstance(message.get("method"), str):
        # A reply to something we never asked is ignored.
        return None if isinstance(message, dict) and "id" in message else failure(None, -32600, "Invalid request")
    if "id" not in message:
        return None
    id, method, params = message["id"], message["method"], message.get("params") or {}
    if not isinstance(params, dict):
        return failure(id, -32602, "Invalid params")
    asked = (params.get("_meta") or {}).get("io.modelcontextprotocol/protocolVersion")
    if asked and asked != MODERN:
        return failure(id, -32022, "Unsupported protocol version", {"supported": [MODERN, *LEGACY], "requested": asked})
    about = {"capabilities": {"tools": {}}, "instructions": INSTRUCTIONS}
    lasting = {"ttlMs": 3_600_000, "cacheScope": "public"} if asked else {}
    try:
        if method == "initialize":
            wanted = params.get("protocolVersion")
            result = {"protocolVersion": wanted if wanted in LEGACY else LEGACY[0], "serverInfo": SERVER, **about}
        elif method == "server/discover":
            result = {"supportedVersions": [MODERN, *LEGACY], **about, **lasting}
        elif method == "ping":
            result = {}
        elif method == "tools/list":
            result = {"tools": TOOLS, **lasting}
        elif method == "tools/call":
            result = call(lift, params)
        else:
            return failure(id, -32601, f"Unknown method: {method}")
    except LookupError as e:
        return failure(id, -32602, str(e))
    except Exception as e:
        print(f"{method}: {type(e).__name__}", file=sys.stderr)    # the type only: no results in a log
        return failure(id, -32603, "Internal error")
    if asked:
        result = {"resultType": "complete", **result, "_meta": {"io.modelcontextprotocol/serverInfo": SERVER}}
    return {"jsonrpc": "2.0", "id": id, "result": result}


def failure(id, code, message, data=None):
    return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message, **({"data": data} if data else {})}}


def main():
    p = argparse.ArgumentParser(description="Lets an AI on this Mac plan your training and read your results, over MCP.")
    p.add_argument("--data", type=Path, default=DATA, help="folder of the database")
    lift = Lift(p.parse_args().data / "lift.db")
    for line in sys.stdin.buffer:
        if not line.strip():
            continue
        try:
            reply = answer(lift, json.loads(line))
        except ValueError:
            reply = failure(None, -32700, "Parse error")
        if reply:
            sys.stdout.buffer.write(json.dumps(reply, default=str).encode() + b"\n")
            sys.stdout.buffer.flush()


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
