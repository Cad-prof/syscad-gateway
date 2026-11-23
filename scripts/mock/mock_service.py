"""Faux service pour tester la gateway sans lancer les vrais services.
Répond à tout en renvoyant ce que la gateway lui a transmis. Variables : NAME, PORT."""
import json, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NAME = os.environ.get("NAME", "mock")
PORT = int(os.environ.get("PORT", "8080"))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _reply(self):
        length = int(self.headers.get("Content-Length") or 0)
        remaining = length
        while remaining > 0:  # lit (et jette) le corps pour compter les octets reçus
            chunk = self.rfile.read(min(65536, remaining))
            if not chunk:
                break
            remaining -= len(chunk)
        if self.path.startswith("/actuator/health"):
            payload = {"status": "UP", "service": NAME}
        elif self.path.startswith("/v3/api-docs"):
            payload = {"openapi": "3.1.0", "info": {"title": NAME, "version": "mock"}}
        else:
            h = self.headers
            payload = {
                "service": NAME,
                "method": self.command,
                "path": self.path,
                "x_user_id": h.get("X-User-Id"),
                "x_user_role": h.get("X-User-Role"),
                "x_request_id": h.get("X-Request-Id"),
                "x_forwarded_for": h.get("X-Forwarded-For"),
                "authorization_present": h.get("Authorization") is not None,
                "body_bytes": length,
            }
        body = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        # En-têtes que les vrais services (Spring) envoient aussi : la gateway ne doit pas les dupliquer
        self.send_header("X-Request-Id", "service-" + (self.headers.get("X-Request-Id") or "none"))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "max-age=60")
        self.send_header("ETag", 'W/"3"')
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    do_GET = do_POST = do_PUT = do_DELETE = do_PATCH = do_HEAD = _reply

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
