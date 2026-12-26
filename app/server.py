"""架空の商品データに計算列を足して返す API（教材用）。"""
import json
import logging
import re
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

import auth
import compute
import configs
import operations
from desk import RECORDS

INSTANCE = socket.gethostname()
MAX_BODY = 64 * 1024
LOCAL_HOST = re.compile(r"(127\.0\.0\.1|localhost)(:\d{1,5})?")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = 10

    def log_message(self, fmt, *args):
        pass  # トークンや式をログに残さない

    def reply(self, status, body):
        data = json.dumps(body, ensure_ascii=False, default=str).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Lab-Instance", INSTANCE)
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def refused(self):
        """手元の端末以外を宛先にした要求と、認証の通らない要求を断る。"""
        if not LOCAL_HOST.fullmatch(self.headers.get("Host", "")):
            self.reply(403, {"detail": "local_host_only"})
            return True
        if not auth.authorized(self.headers.get("Authorization")):
            self.reply(401, {"detail": "authentication_required"})
            return True
        return False

    def read_json(self):
        # application/json だけを受け取る（ブラウザで開いた別サイトのページからは送れない形にする）
        if self.headers.get_content_type() != "application/json":
            self.reply(415, {"detail": "application_json_only"})
            return None
        length = self.headers.get("Content-Length", "")
        if not length.isascii() or not length.isdigit() or int(length) > MAX_BODY:
            self.reply(413, {"detail": "invalid_body_size"})
            return None
        try:
            body = json.loads(self.rfile.read(int(length)))
        except (ValueError, RecursionError):
            body = None
        if not isinstance(body, dict):
            self.reply(422, {"detail": "json_object_only"})
            return None
        return body

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/ready":
            return self.reply(200, {"service": "jusnity-computed-expression-lab", "seed": "record-desk-v1", "instance": INSTANCE})
        if self.refused():
            return None
        if url.path == "/api/records":
            return self.reply(200, {"records": RECORDS})
        if url.path == "/api/receipt":
            nonce = parse_qs(url.query).get("nonce", [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9]{1,64}", nonce):
                return self.reply(422, {"detail": "invalid_nonce"})
            return self.reply(200, {"nonce": nonce, "receipt": operations.receipt(nonce)})
        return self.reply(404, {"detail": "not_found"})

    def do_POST(self):
        if self.refused():
            return None
        path = urlsplit(self.path).path
        if path not in ("/api/extract", "/api/config/preview"):
            return self.reply(404, {"detail": "not_found"})
        body = self.read_json()
        if body is None:
            return None
        try:
            result = compute.extract(body) if path == "/api/extract" else configs.preview(body)
        except (compute.BadRequest, configs.InvalidConfig) as exc:
            return self.reply(422, {"detail": str(exc)})
        return self.reply(200, result)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    auth.check_startup()
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
