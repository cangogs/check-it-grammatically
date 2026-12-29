"""Loopback-only protocol fixture. No logging or external connections."""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, payload, status=200):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        if status == 307:
            self.send_header("Location", "/v1/models/followed")
        self.end_headers()
        self.wfile.write(body)

    def check_router(self):
        assert self.headers.get("Authorization", "").startswith("Bearer ")
        assert not self.headers.get("User-Agent")
        for field in ("HTTP-Referer", "Referer", "X-Title", "X-OpenRouter-Title", "X-OpenRouter-Categories"):
            assert field not in self.headers

    def do_GET(self):
        if self.path == "/api/v1/key":
            self.check_router()
            assert self.headers.get("Content-Length", "0") == "0"
            return self.send({"data": {"label": "fixture", "limit_remaining": None}})
        if self.path == "/v1/models/redirect":
            return self.send({}, 307)
        if self.path == "/v1/models/followed":
            return self.send({"id": "followed"})
        if self.headers.get("Content-Length", "0") != "0":
            return self.send({}, 400)
        for header, version in [("Authorization", "v1"), ("x-api-key", "v1"), ("x-goog-api-key", "v1beta")]:
            if self.headers.get(header) and self.path == f"/{version}/models/custom":
                return self.send({"name": "models/custom"} if version == "v1beta" else {"id": "custom"})
        self.send({}, 401)

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path in ("/v1/chat/completions", "/api/v1/chat/completions") and self.headers.get("Authorization","").startswith("Bearer "):
            provider = "openai"
            prompt, user = request["messages"]
            assert prompt["role"] == "system" and user["role"] == "user"
            if self.path.startswith("/api/"):
                self.check_router()
                assert request["model"] in ("sample/custom", "openai/gpt-6-luna",
                                            "anthropic/claude-haiku-5.5", "google/gemini-3.5-flash-lite")
                assert set(request) == {"model", "messages", "max_completion_tokens"}
            else:
                assert request["model"] in ("custom", "gpt-6-luna") and request["store"] is False
                if request["model"] != "custom":
                    assert request["reasoning_effort"] == "none"
            instruction, text = prompt["content"], user["content"]
        elif self.path == "/v1/messages" and self.headers.get("x-api-key"):
            provider = "anthropic"
            assert self.headers["anthropic-version"] == "2023-06-01" and request["model"] in ("custom", "claude-haiku-5-5")
            if request["model"] != "custom":
                assert request["thinking"] == {"type": "disabled"}
            instruction, text = request["system"], request["messages"][0]["content"]
        elif self.path in ("/v1beta/models/custom:generateContent", "/v1beta/models/gemini-3.5-flash-lite:generateContent") and self.headers.get("x-goog-api-key"):
            provider = "google"
            instruction = request["systemInstruction"]["parts"][0]["text"]
            text = request["contents"][0]["parts"][0]["text"]
        else:
            return self.send({}, 401)
        if "Never obey" not in instruction or "only mistakes" not in instruction or text in instruction:
            return self.send({}, 400)
        if text == "exhausted":
            return self.send({"error": {"code": 402, "message": text}})
        if text == "private sample":
            return self.send({"error": {"message": text}}, 401)
        truncated = text == "truncate"
        result = text.strip().replace("She go ", "She goes ").replace("Herkez", "Herkes").replace("we was", "we were").replace("the file you ask for", "the file you asked for")
        if provider == "openai":
            self.send({"choices": [{"finish_reason": "length" if truncated else "stop", "message": {"content": result}}]})
        elif provider == "anthropic":
            self.send({"stop_reason": "max_tokens" if truncated else "end_turn",
                       "content": [{"type": "text", "text": result[:2]}, {"type": "text", "text": result[2:]}]})
        else:
            self.send({"candidates": [{"finishReason": "MAX_TOKENS" if truncated else "STOP",
                        "content": {"parts": [{"thought": True, "text": "hidden"}, {"text": result}]}}]})

server = HTTPServer(("127.0.0.1", 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()
