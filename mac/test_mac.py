import json, sqlite3, tempfile, threading, unittest, urllib.error, urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from mcp_server import Lift, answer
from receiver import Gate, Store, make_handler, phone_id

SQUAT = {"name": "Squat", "load": 90, "sets": 3, "low": 4, "high": 6}
WEEK = {"monday": "2026-01-05", "title": "Week 2", "sessions": [
    {"date": "2026-01-10", "kind": "lift", "title": "Lift A", "exercises": [SQUAT, {"name": "Élévation", "load": 0, "bodyweight": True, "sets": 2, "low": 10, "high": 15, "failure": True}]},
    {"date": "2026-01-06", "kind": "run", "title": "Easy run", "km": 10}]}
LOG = {"session": "2026-01-05-lift-a", "date": "2026-01-10", "title": "Lift A", "kind": "lift", "done": False, "updated": "2026-01-10T10:00:00Z",
       "exercises": [{"id": "squat", "name": "Squat", "load": 90, "sets": [6, None, 5], "note": "Knee fine"}]}


class MacTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.path = Path(self.folder.name) / "lift.db"
        self.lift = Lift(self.path)
        self.addCleanup(self.folder.cleanup)

    def call(self, tool, fails=False, **args):
        r = answer(self.lift, {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": tool, "arguments": json.loads(json.dumps(args))}})["result"]
        self.assertEqual(r["isError"], fails, r)
        return r["content"][0]["text"]

    def phone(self, *logs, **weights):
        s = Store(self.path)
        try:
            return s.sync({"logs": list(logs), "weights": weights})
        finally:
            s.db.close()

    def test_plan_reaches_the_phone_and_results_come_back(self):
        self.call("save_week", **WEEK)
        week = self.phone()["weeks"][0]
        self.assertEqual([s["id"] for s in week["sessions"]], ["2026-01-05-easy-run", "2026-01-05-lift-a"])
        self.assertEqual([e["id"] for e in week["sessions"][1]["exercises"]], ["squat", "elevation"])
        self.phone(LOG, **{"2026-01-10": 72.1})
        seen = json.loads(self.call("week", day="2026-01-08"))
        self.assertEqual((seen["results"], seen["weights"], seen["plan"]), ([LOG], {"2026-01-10": 72.1}, week))
        self.assertIn("2026-01-10,Lift A,90,0,6 5,Knee fine", self.call("history", exercise=" squat"))
        self.assertIn("Squat,1,2026-01-10,2026-01-10", self.call("history"))
        # A load changed halfway keeps its own reps.
        self.call("import_results", sessions=[{"date": "2025-12-01", "kind": "lift", "title": "Old", "exercises": [
            {"name": "Squat", "load": 80, "reps": [2]}, {"name": "Squat", "load": 70, "reps": [6, 6]}]}])
        self.assertIn("2025-12-01,Old,80,0,2,\n2025-12-01,Old,70,0,6 6,", self.call("history", exercise="Squat"))

    def test_a_plan_cannot_drop_results(self):
        self.call("save_week", **WEEK)
        self.phone(LOG)
        self.assertIn("Lift A", self.call("save_week", fails=True, **{**WEEK, "sessions": WEEK["sessions"][1:]}))
        lift = {**WEEK["sessions"][0], "exercises": WEEK["sessions"][0]["exercises"][1:]}
        self.assertIn("Squat", self.call("save_week", fails=True, **{**WEEK, "sessions": [lift]}))
        # Moving it to another day and dropping what has no results is fine.
        moved = {**WEEK["sessions"][0], "date": "2026-01-11", "exercises": [SQUAT]}
        self.call("save_week", **{**WEEK, "sessions": [moved]})
        self.assertEqual(json.loads(self.call("week", day="2026-01-05"))["results"], [LOG])

    def test_the_users_own_exercises_dont_block_a_plan(self):
        self.call("save_week", **WEEK)
        own = {"id": "own-1", "name": "Curl", "load": 10, "sets": 2, "low": 10, "high": 10}
        empty = {**LOG, "exercises": [], "added": [own]}
        self.phone(empty)
        self.assertEqual(json.loads(self.call("week", day="2026-01-08"))["results"], [empty])
        self.phone({**empty, "exercises": LOG["exercises"] + [{"id": "own-1", "name": "Curl", "load": 10, "sets": [10, 10]}]})
        self.call("save_week", **WEEK)
        self.assertIn("10 10", self.call("history", exercise="Curl"))

    def test_bad_plans(self):
        for change, says in [({"monday": "2026-01-06"}, "Monday"), ({"extra": 1}, "extra"), ({"title": 3}, "string")]:
            self.assertIn(says, self.call("save_week", fails=True, **{**WEEK, **change}))
        for change, says in [({"date": "2026-01-12"}, "week"), ({"exercises": []}, "exercises"), ({"kind": "swim"}, "one of"), ({"date": "10 Jan"}, "dates"),
                             ({"exercises": [{**SQUAT, "low": 8}]}, "range"), ({"exercises": [{**SQUAT, "sets": "3"}]}, "integer")]:
            self.assertIn(says, self.call("save_week", fails=True, **{**WEEK, "sessions": [{**WEEK["sessions"][0], **change}]}))
        self.assertFalse(self.path.exists())
        self.call("save_week", **WEEK)
        taken = [{**WEEK["sessions"][0], "id": "2026-01-05-lift-a", "date": "2026-01-17"}]
        self.assertIn("another week", self.call("save_week", fails=True, monday="2026-01-12", title="Week 3", sessions=taken))

    def test_import_never_touches_the_phone(self):
        old = {"date": "2025-12-30", "kind": "lift", "title": "Lift A", "exercises": [{"name": "Squat", "load": 85, "reps": [6, 6, 6]}]}
        self.phone(LOG)
        said = self.call("import_results", sessions=[old, {**old, "date": "2026-01-10", "session": LOG["session"]}])
        self.assertIn("Imported 1", said); self.assertIn("Left alone", said)
        self.call("import_results", sessions=[old])
        logs = self.phone()["logs"]
        self.assertEqual([l["date"] for l in logs], ["2025-12-30", "2026-01-10"])
        self.assertEqual(logs[1], LOG)
        self.assertEqual(logs[0]["exercises"][0]["sets"], [6, 6, 6])

    def test_an_emptied_result_goes_away(self):
        self.phone(LOG)
        self.assertEqual(self.phone({**LOG, "exercises": [{**LOG["exercises"][0], "sets": [None, None, None], "note": None}]})["logs"], [])

    def test_query_only_reads(self):
        self.phone(LOG)
        self.assertIn("2", self.call("query", sql="SELECT count(*) FROM sets"))
        for sql in ("DELETE FROM logs", "ATTACH '/tmp/x.db' AS x", "PRAGMA writable_schema = 1"):
            self.call("query", fails=True, sql=sql)

    def test_the_door(self):
        store = Store(self.path)
        allowed = [True]
        server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(store, "right", lambda ip: allowed[0]))
        server.RequestHandlerClass.log_message = lambda *a: None
        threading.Thread(target=server.serve_forever, daemon=True).start()
        def post(key, body=b'{"logs": [], "weights": {}}', path="sync"):
            r = urllib.request.Request(f"http://127.0.0.1:{server.server_port}/{path}", data=body, headers={"Authorization": f"Bearer {key}"})
            try:
                with urllib.request.urlopen(r) as f:
                    return f.status
            except urllib.error.HTTPError as e:
                e.close()
                return e.code
        self.assertEqual([post("right"), post("wrong"), post("right", b"{}"), post("right", path="x")], [200, 401, 400, 404])
        allowed[0] = False
        self.assertEqual(post("right"), 403)
        server.shutdown(); server.server_close(); store.db.close()

    def test_only_your_first_phone(self):
        peer = lambda id, user=1, os="iOS": {"ID": id, "UserID": user, "OS": os, "TailscaleIPs": [id]}
        status = {"Self": {"UserID": 1}, "Peer": {i: p for i, p in enumerate([peer("a"), peer("b"), peer("c", 2), peer("d", os="macOS")])}}
        self.assertEqual([phone_id(status, x) for x in "abcde"], ["a", "b", None, None, None])
        gate = Gate(Path(self.folder.name), lambda: status)
        self.assertEqual([gate.allows(x) for x in "cabac"], [False, True, False, True, False])


if __name__ == "__main__":
    unittest.main()
