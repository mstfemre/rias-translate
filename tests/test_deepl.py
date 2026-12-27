import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SCRIPT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts", "deepl.py")


class Fake(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def handle_any(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        server = self.server
        server.seen.append((self.command, self.path, dict(self.headers), body))
        queue = server.replies.get((self.command, self.path), [])
        status, reply = (queue.pop(0) if len(queue) > 1 else queue[0]) if queue else (404, {})
        if not status:  # drop the connection without answering
            self.close_connection = True
            return
        data = reply if isinstance(reply, bytes) else json.dumps(reply).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_DELETE = handle_any


class DeepLTest(unittest.TestCase):
    def setUp(self):
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Fake)
        self.server.seen, self.server.replies = [], {}
        threading.Thread(target=self.server.serve_forever, args=(0.05,), daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = temp.name
        self.env = {"PATH": os.environ.get("PATH", ""), "HOME": self.dir, "DEEPL_AUTH_KEY": "test:fx",
                    "RIAS_DEEPL_HOST": "http://127.0.0.1:%d" % self.server.server_port,
                    "RIAS_TRANSLATE_DATA": os.path.join(self.dir, "data"), "no_proxy": "127.0.0.1"}

    def reply(self, method, path, *replies):
        self.server.replies[(method, path)] = list(replies)

    def run_lines(self, *args):
        done = subprocess.run([sys.executable, SCRIPT, *args], env=self.env, capture_output=True,
                              text=True, timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.stderr, "")
        return [json.loads(line) for line in done.stdout.splitlines()]

    def run_one(self, *args):
        lines = self.run_lines(*args)
        self.assertEqual(len(lines), 1)
        return lines[0]

    def file(self, name, content=b"hello"):
        path = os.path.join(self.dir, name)
        with open(path, "wb") as file:
            file.write(content)
        return path

    def glossary(self, entries=None, **fields):
        path = os.path.join(self.dir, "data", "glossary.json")
        if entries is not None:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as file:
                json.dump({"version": 1, "entries": entries, **fields}, file)
        with open(path) as file:
            return json.load(file)

    def calls(self):
        return [(method, path) for method, path, _, _ in self.server.seen]

    def test_usage(self):
        self.reply("GET", "/v2/usage", (200, {"character_count": 12, "character_limit": 500000}))
        self.assertEqual(self.run_one("usage"), {"ok": True, "count": 12, "limit": 500000})
        self.assertEqual(self.server.seen[0][2]["Authorization"], "DeepL-Auth-Key test:fx")

    def test_usage_errors(self):
        for status, code in ((403, "key"), (456, "quota"), (413, "toolarge"), (404, "notfound"), (500, "failed")):
            self.reply("GET", "/v2/usage", (status, {}))
            result = self.run_one("usage")
            self.assertEqual((result["ok"], result["error"]), (False, code))

    def test_busy_after_two_retries(self):
        self.reply("GET", "/v2/usage", (429, {}))
        self.assertEqual(self.run_one("usage")["error"], "busy")
        self.assertEqual(len(self.server.seen), 3)

    def test_network(self):
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        self.env["RIAS_DEEPL_HOST"] = "http://127.0.0.1:%d" % port
        self.assertEqual(self.run_one("usage")["error"], "network")

    def test_no_key(self):
        del self.env["DEEPL_AUTH_KEY"]
        self.assertEqual(self.run_one("usage")["error"], "key")
        self.assertEqual(self.server.seen, [])

    def test_glossary_create_unchanged_replace_empty(self):
        self.glossary([{"en": " cat\tfood ", "tr": "mama"}, {"en": "Cat food", "tr": "yem"},
                       {"en": "", "tr": "bos"}], extra="kept")
        self.reply("POST", "/v3/glossaries", (200, {"glossary_id": "g1"}), (200, {"glossary_id": "g2"}))
        self.assertEqual(self.run_one("glossary-sync"), {"ok": True, "id": "g1", "entries": 1})
        sent = json.loads(self.server.seen[0][3])
        self.assertEqual(sent["name"], "rias-translate")
        self.assertEqual(sent["dictionaries"][0], {"source_lang": "en", "target_lang": "tr",
                                                   "entries": "cat food\tmama", "entries_format": "tsv"})
        self.assertEqual(sent["dictionaries"][1]["entries"], "mama\tcat food\nyem\tCat food")
        saved = self.glossary()
        self.assertEqual((saved["deeplId"], saved["extra"], len(saved["entries"])), ("g1", "kept", 3))
        self.assertEqual(len(saved["syncedHash"]), 64)

        self.reply("GET", "/v3/glossaries/g1", (200, {"glossary_id": "g1"}))
        self.assertTrue(self.run_one("glossary-sync")["unchanged"])
        self.assertEqual(self.calls()[1:], [("GET", "/v3/glossaries/g1")])

        self.glossary([{"en": "dog", "tr": "it"}], deeplId="g1", syncedHash=saved["syncedHash"])
        self.reply("DELETE", "/v3/glossaries/g1", (204, b""))
        self.assertEqual(self.run_one("glossary-sync")["id"], "g2")
        self.assertEqual(self.calls()[-2:], [("POST", "/v3/glossaries"), ("DELETE", "/v3/glossaries/g1")])

        self.glossary([], deeplId="g2", syncedHash="x")
        self.assertEqual(self.run_one("glossary-sync"), {"ok": True, "id": "", "entries": 0})  # 404 ignored
        self.assertEqual(self.calls()[-1], ("DELETE", "/v3/glossaries/g2"))
        self.assertEqual((self.glossary()["deeplId"], self.glossary()["syncedHash"]), ("", ""))

    def test_glossary_unchanged_but_gone_or_offline(self):
        self.glossary([{"en": "a", "tr": "b"}])
        self.reply("POST", "/v3/glossaries", (200, {"glossary_id": "g1"}), (200, {"glossary_id": "g2"}))
        self.run_one("glossary-sync")
        self.reply("GET", "/v3/glossaries/g1", (0, b""))
        self.assertEqual(self.run_one("glossary-sync"), {"ok": True, "id": "g1", "entries": 1, "unchanged": True})
        self.server.seen.clear()
        self.reply("GET", "/v3/glossaries/g1", (404, {}))
        self.assertEqual(self.run_one("glossary-sync"), {"ok": True, "id": "g2", "entries": 1})
        self.assertEqual(self.calls(), [("GET", "/v3/glossaries/g1"), ("POST", "/v3/glossaries")])
        self.assertEqual(self.glossary()["deeplId"], "g2")

    def test_doc_drops_stale_glossary(self):
        source = self.file("a.txt")
        for status in (400, 404):
            self.server.seen.clear()
            self.glossary([], deeplId="gone", syncedHash="h", extra="kept")
            self.reply("POST", "/v2/document", (status, {}), (200, {"document_id": "D", "document_key": "K"}))
            self.reply("POST", "/v2/document/D", (200, {"status": "done", "billed_characters": 5}))
            self.reply("POST", "/v2/document/D/result", (200, b"ok"))
            lines = self.run_lines("doc", source, "--to", "tr", "--from", "en")
            self.assertEqual(lines[:2], [{"stage": "upload"}, {"stage": "notice", "notice": "glossary"}])
            self.assertEqual(lines[-1]["stage"], "done")
            self.assertIn(b"glossary_id", self.server.seen[0][3])
            self.assertNotIn(b"glossary_id", self.server.seen[1][3])
            self.assertEqual((self.glossary()["deeplId"], self.glossary()["extra"]), ("", "kept"))

    def test_glossary_unsupported_pair(self):
        self.glossary([{"en": "a", "tr": "b"}], deeplId="old", syncedHash="")
        self.reply("POST", "/v3/glossaries", (400, {"message": "Unsupported language pair"}))
        self.assertEqual(self.run_one("glossary-sync")["error"], "glossary")
        self.assertEqual(self.glossary()["deeplId"], "old")
        self.assertEqual(len(self.server.seen), 1)

    def test_doc_flow(self):
        self.glossary([], deeplId="g1")
        source = self.file("report.docx", b"\x00original\r\n")
        self.file("report.TR.docx", b"keep me")
        self.reply("POST", "/v2/document", (200, {"document_id": "D", "document_key": "K"}))
        self.reply("POST", "/v2/document/D", (200, {"status": "translating", "seconds_remaining": 0}),
                   (200, {"status": "done", "billed_characters": 50000}))
        self.reply("POST", "/v2/document/D/result", (200, b"\x00translated"))
        lines = self.run_lines("doc", source, "--to", "tr", "--from", "en")
        out = os.path.join(self.dir, "report.TR-2.docx")
        self.assertEqual(lines, [{"stage": "upload"}, {"stage": "translating", "remaining": None},
                                 {"stage": "translating", "remaining": 0}, {"stage": "download"},
                                 {"stage": "done", "out": out, "billed": 50000}])
        with open(out, "rb") as file:
            self.assertEqual(file.read(), b"\x00translated")
        with open(os.path.join(self.dir, "report.TR.docx"), "rb") as file:
            self.assertEqual(file.read(), b"keep me")
        self.assertEqual([n for n in os.listdir(self.dir) if n.endswith(".tmp")], [])
        upload = self.server.seen[0]
        self.assertIn("multipart/form-data; boundary=", upload[2]["Content-Type"])
        for piece in (b'name="target_lang"\r\n\r\nTR\r\n', b'name="source_lang"\r\n\r\nEN\r\n',
                      b'name="glossary_id"\r\n\r\ng1\r\n', b'filename="report.docx"', b"\x00original\r\n\r\n--"):
            self.assertIn(piece, upload[3])
        self.assertEqual(json.loads(self.server.seen[1][3]), {"document_key": "K"})

    def test_glossary_limit_deletes_old_and_retries(self):
        for status, reply in ((456, {}), (403, {"message": "Glossary limit reached"}),
                              (400, {"message": "Maximum number of glossaries"})):
            self.server.seen.clear()
            self.glossary([{"en": "a", "tr": "b"}], deeplId="old", syncedHash="")
            self.reply("POST", "/v3/glossaries", (status, reply), (200, {"glossary_id": "new"}))
            self.reply("DELETE", "/v3/glossaries/old", (204, b""))
            self.assertEqual(self.run_one("glossary-sync")["id"], "new")
            self.assertEqual(self.calls(), [("POST", "/v3/glossaries"), ("DELETE", "/v3/glossaries/old"),
                                            ("POST", "/v3/glossaries")])
            self.assertEqual(self.glossary()["deeplId"], "new")

    def test_glossary_limit_retries_only_once(self):
        self.glossary([{"en": "a", "tr": "b"}], deeplId="old", syncedHash="x")
        self.reply("POST", "/v3/glossaries", (456, {}))
        self.reply("DELETE", "/v3/glossaries/old", (204, b""))
        self.assertEqual(self.run_one("glossary-sync")["error"], "quota")
        self.assertEqual(len(self.server.seen), 3)
        self.assertEqual((self.glossary()["deeplId"], self.glossary()["syncedHash"]), ("", ""))

    def test_doc_retries_and_doc_becomes_docx(self):
        self.reply("POST", "/v2/document", (200, {"document_id": "D", "document_key": "K"}))
        self.reply("POST", "/v2/document/D", (0, b""), (503, {}), (200, {"status": "done", "billed_characters": 1}))
        self.reply("POST", "/v2/document/D/result", (500, {}), (200, b"ok"))
        lines = self.run_lines("doc", self.file("old.doc"), "--to", "en")
        self.assertEqual(lines[-1], {"stage": "done", "out": os.path.join(self.dir, "old.EN.docx"), "billed": 1})
        self.assertEqual(len(self.server.seen), 6)

    def test_doc_gives_up_after_four_retries(self):
        self.reply("POST", "/v2/document", (200, {"document_id": "D", "document_key": "K"}))
        self.reply("POST", "/v2/document/D", (502, {}))
        self.assertEqual(self.run_lines("doc", self.file("a.txt"), "--to", "tr")[-1]["error"], "failed")
        self.assertEqual(len(self.server.seen), 6)

    def test_doc_errors(self):
        self.reply("POST", "/v2/document", (200, {"document_id": "D", "document_key": "K"}))
        self.reply("POST", "/v2/document/D", (200, {"status": "error", "error_message": "Source is target"}))
        source = self.file("a.txt")
        self.assertEqual(self.run_lines("doc", source, "--to", "en")[-1],
                         {"stage": "error", "error": "failed", "message": "Source is target"})
        self.assertIn(b"EN-US", self.server.seen[0][3])
        self.assertNotIn(b"glossary_id", self.server.seen[0][3])
        big = self.file("big.txt", b"")
        os.truncate(big, 30 * 1024 * 1024 + 1)
        for path, code in ((big, "toolarge"), (self.file("a.zip"), "unsupported"),
                           (os.path.join(self.dir, "none.txt"), "notfound")):
            self.assertEqual(self.run_one("doc", path, "--to", "tr")["error"], code)

    def test_estimate_txt(self):
        self.reply("GET", "/v2/usage", (200, {"character_count": 100, "character_limit": 500000}))
        path = self.file("n.txt", "çğ ok".encode())
        self.assertEqual(self.run_one("doc-estimate", path), {
            "ok": True, "name": "n.txt", "size": 7, "chars": 5, "billed": 5, "minimum": False,
            "remaining": 499900})

    def test_estimate_pdf_without_usage(self):
        self.reply("GET", "/v2/usage", (403, {}))
        self.assertEqual(self.run_one("doc-estimate", self.file("p.PDF")), {
            "ok": True, "name": "p.PDF", "size": 5, "chars": 0, "billed": 50000, "minimum": True,
            "remaining": None})


if __name__ == "__main__":
    unittest.main()
