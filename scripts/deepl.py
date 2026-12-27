#!/usr/bin/env python3
"""DeepL calls the shell can't make itself: usage, glossary upload and documents.

Every command prints JSON on stdout. Handled errors exit 0; docs/DURUM.md has the contract.
"""
import argparse
import hashlib
import http.client
import json
import os
import re
import secrets
import sys
import tempfile
import time
import urllib.error
import urllib.request

MAX_FILE = 30 * 1024 * 1024
MINIMUM = 50000
MINIMUM_TYPES = {"docx", "doc", "pptx", "xlsx", "pdf", "odt", "rtf", "jpg", "jpeg", "png"}
TEXT_TYPES = {"txt", "htm", "html", "srt", "xlf", "xliff"}
TIMEOUT = 20
UPLOAD_TIMEOUT = 120
BACKOFF = (0.7, 1.4)
POLL_RETRIES = 4
POLL_BACKOFF = 2
DOC_TIMEOUT = 20 * 60
LANGS = {"en": ("EN", "EN-US"), "tr": ("TR", "TR")}  # source_lang, target_lang

STATUS = {
    403: ("key", "DeepL rejected the API key"),
    404: ("notfound", "DeepL could not find it"),
    413: ("toolarge", "Too large for DeepL"),
    429: ("busy", "DeepL is busy, try again"),
    456: ("quota", "DeepL quota is used up"),
}


class Failure(Exception):
    def __init__(self, code, message, status=0, detail=""):
        super().__init__(message)
        self.code, self.message = code, message
        self.status, self.detail = status, detail


def emit(value):
    print(json.dumps(value, ensure_ascii=False), flush=True)


def api_key():
    key = os.environ.get("DEEPL_AUTH_KEY", "").strip()
    if not key:
        try:
            with open(os.path.expanduser("~/.config/rias-translate/deepl.key"), encoding="utf-8") as file:
                key = file.read().strip()
        except (OSError, UnicodeError):
            key = ""
    if not re.fullmatch(r"[\x21-\x7e]{1,200}", key):
        raise Failure("key", "No usable DeepL API key")
    return key


def request(method, path, body=None, content_type="application/json", timeout=TIMEOUT):
    key = api_key()
    host = os.environ.get("RIAS_DEEPL_HOST") or (
        "https://api-free.deepl.com" if key.endswith(":fx") else "https://api.deepl.com")
    if isinstance(body, dict):
        body = json.dumps(body).encode()
    headers = {"Authorization": "DeepL-Auth-Key " + key, "User-Agent": "rias-translate"}
    if body is not None:
        headers["Content-Type"] = content_type
    for attempt in range(len(BACKOFF) + 1):
        try:
            call = urllib.request.Request(host.rstrip("/") + path, data=body, headers=headers, method=method)
            with urllib.request.urlopen(call, timeout=timeout) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code == 429 and attempt < len(BACKOFF):
                time.sleep(BACKOFF[attempt])
                continue
            try:
                data = json.loads(error.read())
                detail = " ".join(str(data[k]) for k in ("message", "detail") if data.get(k))[:200]
            except (OSError, ValueError, AttributeError, http.client.HTTPException):
                detail = ""
            code, message = STATUS.get(error.code, ("failed", "DeepL error %d" % error.code))
            if code == "failed" and detail:
                message += ": " + detail
            raise Failure(code, message, error.code, detail) from None
        except (OSError, http.client.HTTPException):
            raise Failure("network", "Could not reach DeepL") from None


def request_json(method, path, body=None, **options):
    try:
        data = json.loads(request(method, path, body, **options))
    except ValueError:
        data = None
    if not isinstance(data, dict):
        raise Failure("failed", "Unexpected answer from DeepL")
    return data


def usage_numbers():
    data = request_json("GET", "/v2/usage")
    count, limit = data.get("character_count"), data.get("character_limit")
    if not isinstance(count, int) or not isinstance(limit, int):
        raise Failure("failed", "Unexpected answer from DeepL")
    return count, limit


def usage(_args):
    count, limit = usage_numbers()
    emit({"ok": True, "count": count, "limit": limit})


# Glossary

def glossary_path():
    data = os.environ.get("RIAS_TRANSLATE_DATA") or os.path.expanduser("~/.local/share/rias-translate")
    return os.path.join(data, "glossary.json")


def load_glossary():
    try:
        with open(glossary_path(), encoding="utf-8") as file:
            data = json.load(file)
    except FileNotFoundError:
        return {"version": 1, "entries": [], "deeplId": "", "syncedHash": ""}
    except (OSError, ValueError):
        data = None
    if not isinstance(data, dict) or not isinstance(data.get("entries", []), list):
        raise Failure("glossary", "glossary.json can't be read")
    return data


def write_temp(path, content):
    handle, temp = tempfile.mkstemp(prefix=".rias-", suffix=".tmp", dir=os.path.dirname(path) or ".")
    try:
        with os.fdopen(handle, "wb") as file:
            file.write(content)
    except BaseException:
        os.unlink(temp)
        raise
    return temp


def save_ids(glossary_id, synced):
    # Read again: the entries may have been edited while we were uploading.
    data = load_glossary()
    data["deeplId"], data["syncedHash"] = glossary_id, synced
    path = glossary_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    temp = write_temp(path, json.dumps(data, ensure_ascii=False).encode())
    try:
        os.replace(temp, path)
    except OSError:
        os.unlink(temp)
        raise


def term(value):
    if not isinstance(value, str):
        return ""
    return re.sub(r"[\x00-\x1f\x7f-\x9f\u2028\u2029]", " ", value).strip()


def directions(entries):
    """TSV for en→tr and tr→en; the first entry wins for a repeated source."""
    pairs = [(term(e.get("en")), term(e.get("tr"))) for e in entries if isinstance(e, dict)]
    pairs = [(en, tr) for en, tr in pairs if en and tr]
    result = []
    for source, target in ((0, 1), (1, 0)):
        seen = {}
        for pair in pairs:
            seen.setdefault(pair[source].lower(), pair[source] + "\t" + pair[target])
        result.append("\n".join(seen.values()))
    return result


def glossary_url(glossary_id):
    return "/v3/glossaries/" + urllib.request.quote(glossary_id, safe="")


def glossary_gone(glossary_id):
    """Deleted on deepl.com, or it belongs to another key. Offline counts as still there."""
    try:
        request("GET", glossary_url(glossary_id))
    except Failure as error:
        if error.status == 404:
            return True
        if error.code != "network":
            raise
    return False


def delete_glossary(glossary_id):
    try:
        request("DELETE", glossary_url(glossary_id))
    except Failure as error:
        if error.status != 404:
            raise


def no_room(error):
    """Whether creating a glossary failed because no more may be stored."""
    if error.status == 456:
        return True
    return error.status in (400, 403) and any(w in error.detail.lower() for w in ("limit", "maximum"))


def glossary_sync(_args):
    data = load_glossary()
    old = str(data.get("deeplId") or "")
    en_tr, tr_en = directions(data.get("entries", []))
    if not en_tr:
        if old:
            delete_glossary(old)
        if old or data.get("syncedHash"):
            save_ids("", "")
        emit({"ok": True, "id": "", "entries": 0})
        return
    count = len(en_tr.split("\n"))
    synced = hashlib.sha256((en_tr + "\n\n" + tr_en).encode()).hexdigest()
    if old and data.get("syncedHash") == synced:
        if not glossary_gone(old):
            emit({"ok": True, "id": old, "entries": count, "unchanged": True})
            return
        save_ids("", "")
        old = ""
    body = {"name": "rias-translate", "dictionaries": [
        {"source_lang": source, "target_lang": target, "entries": entries, "entries_format": "tsv"}
        for source, target, entries in (("en", "tr", en_tr), ("tr", "en", tr_en))]}
    try:
        try:
            created = request_json("POST", "/v3/glossaries", body)
        except Failure as error:
            if not (old and no_room(error)):
                raise
            # The plan has no room for a second glossary: drop the old one first.
            delete_glossary(old)
            save_ids("", "")
            old = ""
            created = request_json("POST", "/v3/glossaries", body)
    except Failure as error:
        if error.status == 400 and "support" in error.detail.lower():
            raise Failure("glossary", "DeepL has no glossary for this language pair") from None
        raise
    new = created.get("glossary_id")
    if not isinstance(new, str) or not new:
        raise Failure("failed", "Unexpected answer from DeepL")
    save_ids(new, synced)
    if old and old != new:
        try:
            delete_glossary(old)
        except Failure:
            pass  # the new one is in place; a leftover is harmless
    emit({"ok": True, "id": new, "entries": count})


# Documents

def check_file(path):
    """Returns (extension, size) of a file DeepL can take."""
    if not os.path.isfile(path):
        raise Failure("notfound", "File not found")
    kind = os.path.splitext(path)[1][1:].lower()
    if kind not in MINIMUM_TYPES | TEXT_TYPES:
        raise Failure("unsupported", "This file type is not supported")
    size = os.path.getsize(path)
    if size > MAX_FILE:
        raise Failure("toolarge", "The file is larger than 30 MB")
    return kind, size


def read_file(path):
    try:
        with open(path, "rb") as file:
            return file.read()
    except OSError:
        raise Failure("failed", "The file can't be read") from None


def doc_estimate(args):
    kind, size = check_file(args.file)
    minimum = kind in MINIMUM_TYPES
    chars = 0
    if not minimum:
        raw = read_file(args.file)
        encoding = "utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig"
        chars = len(raw.decode(encoding, errors="replace"))
    try:
        count, limit = usage_numbers()
        remaining = max(0, limit - count)
    except Failure:
        remaining = None
    emit({"ok": True, "name": os.path.basename(args.file), "size": size, "chars": chars,
          "billed": MINIMUM if minimum else chars, "minimum": minimum, "remaining": remaining})


def multipart(fields, name, content):
    boundary = "rias-" + secrets.token_hex(16)
    parts = []
    for field, value in fields.items():
        parts.append(('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n'
                      % (boundary, field, value)).encode())
    safe = name.replace("\\", "_").replace('"', "_").replace("\r", "_").replace("\n", "_")
    parts.append(('--%s\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\n'
                  'Content-Type: application/octet-stream\r\n\r\n' % (boundary, safe))
                 .encode("utf-8", errors="replace"))
    parts += [content, ("\r\n--%s--\r\n" % boundary).encode()]
    return b"".join(parts), "multipart/form-data; boundary=" + boundary


def save_new(path, target, content):
    """Writes name.TR.ext next to the original, without ever replacing a file."""
    stem, ext = os.path.splitext(os.path.abspath(path))
    if ext.lower() == ".doc":
        ext = ".docx"  # what DeepL sends back for .doc
    temp = write_temp(stem, content)
    try:
        mask = os.umask(0)
        os.umask(mask)
        os.chmod(temp, 0o666 & ~mask)
        number = 1
        while True:
            out = "%s.%s%s%s" % (stem, target.upper(), "-%d" % number if number > 1 else "", ext)
            number += 1
            try:
                os.link(temp, out)
                return out
            except FileExistsError:
                continue
            except OSError:  # no hard links on this filesystem
                if os.path.lexists(out):
                    continue
                os.rename(temp, out)
                return out
    finally:
        if os.path.lexists(temp):
            os.unlink(temp)


def persist(deadline, call, *args, **options):
    """Retries network and server errors: the document is already paid for."""
    for attempt in range(POLL_RETRIES + 1):
        if time.monotonic() >= deadline:
            raise Failure("failed", "timeout")
        try:
            return call(*args, **options)
        except Failure as error:
            if attempt == POLL_RETRIES or not (error.code == "network" or 500 <= error.status < 600):
                raise
            time.sleep(POLL_BACKOFF)


def doc(args):
    check_file(args.file)
    # Found out now, not after DeepL has billed the translation.
    if not os.access(os.path.dirname(os.path.abspath(args.file)), os.W_OK):
        raise Failure("failed", "Can't write next to the file")
    fields = {"target_lang": LANGS[args.to][1]}
    if args.source:
        fields["source_lang"] = LANGS[args.source][0]
        glossary_id = ""
        if args.source != args.to:
            try:
                glossary_id = str(load_glossary().get("deeplId") or "")
            except Failure:
                pass
        if re.fullmatch(r"[\w-]+", glossary_id):
            fields["glossary_id"] = glossary_id
    content = read_file(args.file)

    def upload():
        body, content_type = multipart(fields, os.path.basename(args.file), content)
        return request_json("POST", "/v2/document", body, content_type=content_type, timeout=UPLOAD_TIMEOUT)

    emit({"stage": "upload"})
    try:
        sent = upload()
    except Failure as error:
        if "glossary_id" not in fields or error.status not in (400, 404):
            raise
        # The stored glossary is no good any more: translate without it.
        save_ids("", load_glossary().get("syncedHash", ""))
        del fields["glossary_id"]
        emit({"stage": "notice", "notice": "glossary"})
        sent = upload()
    document, document_key = sent.get("document_id"), sent.get("document_key")
    if not isinstance(document, str) or not isinstance(document_key, str):
        raise Failure("failed", "Unexpected answer from DeepL")
    url = "/v2/document/" + urllib.request.quote(document, safe="")
    secret = {"document_key": document_key}

    emit({"stage": "translating", "remaining": None})
    deadline = time.monotonic() + DOC_TIMEOUT
    while True:
        status = persist(deadline, request_json, "POST", url, secret)
        state = status.get("status")
        if state == "done":
            break
        if state == "error":
            raise Failure("failed", str(status.get("error_message") or status.get("message")
                                        or "DeepL could not translate the document")[:200])
        if state not in ("queued", "translating"):
            raise Failure("failed", "Unexpected answer from DeepL")
        left = status.get("seconds_remaining")
        # DeepL now and then answers with absurdly large estimates.
        if not isinstance(left, (int, float)) or not 0 <= left <= 86400:
            left = None
        emit({"stage": "translating", "remaining": left})
        time.sleep(max(1, min(2 if left is None else left, 5)))

    emit({"stage": "download"})
    result = persist(deadline, request, "POST", url + "/result", secret, timeout=UPLOAD_TIMEOUT)
    try:
        out = save_new(args.file, args.to, result)
    except OSError:
        raise Failure("failed", "Could not save the translation") from None
    emit({"stage": "done", "out": out, "billed": status.get("billed_characters")})


class Parser(argparse.ArgumentParser):
    def error(self, message):
        raise Failure("failed", "Bad arguments: " + message[:150])


def main(argv):
    parser = Parser(prog="deepl.py")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("usage").set_defaults(run=usage)
    commands.add_parser("glossary-sync").set_defaults(run=glossary_sync)
    estimate = commands.add_parser("doc-estimate")
    estimate.add_argument("file")
    estimate.set_defaults(run=doc_estimate)
    translate = commands.add_parser("doc")
    translate.add_argument("file")
    translate.add_argument("--to", required=True, choices=LANGS)
    translate.add_argument("--from", dest="source", choices=LANGS)
    translate.set_defaults(run=doc)
    try:
        args = parser.parse_args(argv)
        args.run(args)
    except Exception as error:  # never a traceback: the shell reads stdout
        if not isinstance(error, Failure):
            error = Failure("failed", "Unexpected error (%s)" % type(error).__name__)
        head = {"stage": "error"} if argv[:1] == ["doc"] else {"ok": False}
        emit({**head, "error": error.code, "message": error.message})


if __name__ == "__main__":
    main(sys.argv[1:])
