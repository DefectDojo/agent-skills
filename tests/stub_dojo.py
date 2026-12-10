#!/usr/bin/env python3
"""A stand-in DefectDojo instance for exercising dd-api without a real server.

Run as:  stub_dojo.py <port> <mode>

Modes:
  pro          Pro instance, valid token, synchronous import
  pro-async    Pro instance, valid token, background import that finishes
  pro-failing  Pro instance, background import that ends in Failed
  oss          open source instance: /api/mcp/ does not exist (404)
  no-priority  passes the Pro probe but serves findings without the priority
               field, the shape a defeated edition gate sees against open source
  expired      Pro instance that rejects the token. Like DefectDojo Pro, it
               answers 403 with code "authentication_failed", not 401

The stub asserts the auth header format itself, so a regression to "Bearer"
shows up as an authentication failure in the tests rather than silently
passing.
"""

import json
import re
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse

MODE = "pro"
VALID_TOKEN = "0123456789abcdef0123456789abcdef01234567"
# A service-user token. Its underscores are what an earlier redaction pattern
# stopped at, so the tests use it to prove the whole token is masked.
SERVICE_TOKEN = "ddsu_test_0123456789abcdef_0123456789abcdef"
# Bytes of a tiny "PDF" with NULs in it, so a download that passes the body
# through a shell variable loses bytes and fails the size check.
PDF_BYTES = b"%PDF-1.4\n\x00\x01\x02binary\x00body\n\x00%%EOF\n"
# Findings returned by the list endpoint, deliberately not in priority order.
FINDINGS = [
    {"id": 4711, "title": "SQL Injection", "priority": 92},
    {"id": 4712, "title": "Outdated lodash", "priority": 1094.6},
    {"id": 4713, "title": "Verbose error page", "priority": 15},
]
# How many times the test status has been polled, used to simulate an import
# that is still processing on the first look and terminal on the next.
POLL_COUNT = {"n": 0}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, code, payload):
        body = json.dumps(payload).encode()
        return self._send_bytes(code, body, "application/json")

    def _send_bytes(self, code, body, content_type):
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _auth_ok(self):
        header = self.headers.get("Authorization", "")
        if MODE == "expired":
            return False
        # DefectDojo uses the "Token" scheme, never "Bearer".
        if not header.startswith("Token "):
            return False
        return header.split(" ", 1)[1].strip() in (VALID_TOKEN, SERVICE_TOKEN)

    def _reject_token(self):
        # DefectDojo Pro runs session authentication first, so DRF turns every
        # 401 into a 403. The code in the body is the only way to tell a bad
        # token from a role that forbids the action.
        return self._send(403, {"detail": "Invalid token.", "code": "authentication_failed"})

    def do_GET(self):
        path = self.path.split("?", 1)[0]

        if path.startswith("/api/mcp/"):
            if MODE == "oss":
                return self._send(404, {"detail": "Not found."})
            if not self._auth_ok():
                return self._reject_token()
            if path == "/api/mcp/defectdojo_information/version/":
                return self._send(200, {"version": "3.3.0"})
            if path == "/api/mcp/defectdojo_information/feature_flags/":
                return self._send(200, [{"id": "reachability", "value": True}])
            return self._send(404, {"detail": "Not found."})

        if not self._auth_ok():
            return self._reject_token()

        if path == "/api/v2/user_profile/":
            return self._send(200, {"username": "tester", "email": "tester@example.com"})

        # Paths that exist only to exercise dd-api's error translation.
        if path == "/api/v2/forbidden/":
            return self._send(403, {"detail": "You do not have permission to perform this action.",
                                    "code": "permission_denied"})
        if path == "/api/v2/feature-off/":
            return self._send(403, {"detail": "Executive insights are turned off on this instance.",
                                    "code": "feature_disabled", "feature": "executive_insights"})
        if path == "/api/v2/licence-limit/":
            return self._send(402, {"detail": "The finding limit for this licence has been reached."})
        if path == "/api/v2/throttled/":
            return self._send(429, {"detail": "Request was throttled. Expected available in 30 seconds."})
        if path == "/api/v2/echo-auth/":
            # A server error that echoes the request's credential, so the tests
            # can check that dd-api masks it before printing.
            return self._send(500, {"detail": "bad header: " + self.headers.get("Authorization", "")})

        if path == "/api/v2/generated_reports/6/download/":
            return self._send_bytes(200, PDF_BYTES, "application/pdf")
        if path == "/api/v2/generated_reports/7/download/":
            return self._send(400, {"detail": "Report is not ready for download."})

        if path.startswith("/api/v2/tests/"):
            POLL_COUNT["n"] += 1
            if POLL_COUNT["n"] < 2:
                status = "Processing"
            else:
                status = "Failed" if MODE == "pro-failing" else "Processed"
            return self._send(200, {"id": 77, "status": status})

        if path == "/api/v2/findings/":
            # DefectDojo Pro has accepted o=priority and o=-priority since 3.4.0,
            # and from 3.6.0 it refuses unknown query parameters with a 400.
            query = parse_qs(urlparse(self.path).query)
            if "sort" in query:
                return self._send(400, {"sort": ["Unknown query parameter."]})
            results = [dict(f) for f in FINDINGS]
            for o in query.get("o", []):
                if o.lstrip("-") == "priority":
                    results.sort(key=lambda f: f["priority"], reverse=o.startswith("-"))
            if MODE == "no-priority":
                for f in results:
                    del f["priority"]
            return self._send(200, {"count": len(results), "results": results})

        return self._send(404, {"detail": "Not found."})

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else b""

        if not self._auth_ok():
            return self._reject_token()

        if path == "/api/v2/risk_acceptance/":
            # Findings 4712 and 4713 sit in different engagements here, as in
            # DefectDojo, which refuses a new acceptance that spans engagements.
            payload = json.loads(body or b"{}")
            if {4712, 4713} <= set(payload.get("accepted_findings", [])):
                return self._send(403, {"detail": "You are not permitted to add findings from multiple engagements",
                                        "code": "permission_denied"})
            return self._send(201, {"id": 31, "accepted_findings": payload.get("accepted_findings", [])})

        if path == "/api/v2/sbom-import/":
            # The SBOM endpoint parses multipart only; a JSON content type is a 415.
            content_type = self.headers.get("Content-Type", "")
            if not content_type.startswith("multipart/form-data"):
                return self._send(415, {"detail": f'Unsupported media type "{content_type}" in request.'})
            fields = set(re.findall(rb'name="([^"]+)"', body))
            if b"scan_type" not in fields:
                return self._send(400, {"scan_type": ["This field is required."]})
            return self._send(201, {"task_id": None, "status": "COMPLETED"})

        if path in ("/api/v2/import-scan/", "/api/v2/reimport-scan/"):
            # The real importer reads snake_case form fields and silently ignores
            # anything else, then complains that the field is missing. Mirror the
            # two checks that bit in a live smoke test so a flag-name regression
            # in dd-api fails here instead of against a customer's instance.
            fields = set(re.findall(rb'name="([^"]+)"', body))
            if b"scan_type" not in fields:
                return self._send(400, ["scan_type parameter missing"])
            if b"auto_create_context" in fields and b"product_name" not in fields and b"test" not in fields:
                return self._send(400, ["product_name parameter missing"])
            background = MODE in ("pro-async", "pro-failing")
            return self._send(201, {
                "test": 77,
                "test_id": 77,
                "engagement_id": 12,
                "product_id": 5,
                "product_type_id": 1,
                "message": "processing",
                "background_import": background,
            })

        if path == "/api/v2/findings/9999/close/":
            return self._send(403, {"detail": "You do not have permission to perform this action.",
                                    "code": "permission_denied"})
        if path.endswith("/close/"):
            # The real close view indexes validated_data["is_mitigated"] without a
            # default, so a body that omits it is a 500 in production. Refuse it
            # here so dd-api can never regress to posting an empty object.
            try:
                payload = json.loads(body or b"{}")
            except ValueError:
                payload = {}
            if "is_mitigated" not in payload:
                return self._send(400, {"is_mitigated": ["This field is required."]})
            return self._send(200, {"id": 4711, "active": False, "is_mitigated": True})
        if path.endswith("/verify/"):
            return self._send(200, {"id": 4711, "verified": True})
        if path == "/api/v2/findings/8888/notes/":
            return self._send(500, {"detail": "note storage unavailable"})
        if path.endswith("/notes/"):
            return self._send(201, {"id": 900, "entry": "recorded"})

        return self._send(404, {"detail": "Not found."})


if __name__ == "__main__":
    if sys.argv[1:] == ["--pdf-bytes"]:
        # The tests compare a download against these exact bytes.
        sys.stdout.buffer.write(PDF_BYTES)
        sys.exit(0)
    port = int(sys.argv[1])
    MODE = sys.argv[2] if len(sys.argv) > 2 else "pro"
    HTTPServer(("127.0.0.1", port), Handler).serve_forever()
