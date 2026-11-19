import json
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from types import SimpleNamespace

from model_adapter import ChatModel, InvalidModelOutput, ModelUnavailable, parse_decision


def provider_body(content):
    return json.dumps({"choices": [{"finish_reason": "stop", "message": {"content": content}}]}).encode()


class ModelTests(unittest.TestCase):
    def test_strict_action_shape(self):
        for invalid in (
            '{"reply":"valid","tool":"get_training_status"}',
            '{"tool":"unknown"}',
            '{"reply":""}',
            '{"reply":"试帖\\u0000"}',
            '{"reply":"first","reply":"second"}',
            '{"reply":12}',
        ):
            with self.subTest(invalid=invalid), self.assertRaises(InvalidModelOutput):
                parse_decision(provider_body(invalid), allow_tool=True)
        with self.assertRaises(InvalidModelOutput):
            parse_decision(provider_body('{"tool":"request_trial_token"}'), allow_tool=False)

    def test_malformed_provider_envelope(self):
        for body in (
            {"choices": [{"message": None}]},
            {"choices": [{"message": "invalid"}]},
            {"choices": [None]},
        ):
            with self.subTest(body=body), self.assertRaises(InvalidModelOutput):
                parse_decision(json.dumps(body).encode(), allow_tool=True)

    def test_local_openai_compatible_response_and_tool_feedback_privacy(self):
        exchanges = []

        class Endpoint(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                pass

            def do_POST(self):
                payload = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                inputs = json.loads(payload["messages"][-1]["content"])
                exchanges.append((self.path, self.headers.get("Authorization"), inputs))
                output = '{"reply":"试帖已可查阅。"}' if "tool_result" in inputs else '{"tool":"request_trial_token"}'
                self.send_response(200)
                self.end_headers()
                self.wfile.write(provider_body(output))

        with HTTPServer(("127.0.0.1", 0), Endpoint) as server:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                model = ChatModel(f"http://127.0.0.1:{server.server_port}/v1", "mock-model", "test-key")
                turn = SimpleNamespace(quest_state="qualified", message="试帖", history=["玩家：请教"])
                proposal = model.decide(turn, "教习", None, 2.0)
                self.assertEqual(proposal, {"tool": "request_trial_token"})
                feedback = {"name": proposal["tool"], "success": True}
                self.assertEqual(model.decide(turn, "教习", feedback, 2.0),
                                 {"reply": "试帖已可查阅。"})
            finally:
                server.shutdown()
                thread.join(timeout=3)
        self.assertEqual(exchanges[0], ("/v1/chat/completions", "Bearer test-key",
                                       {"npc_role": "教习", "quest_state": "qualified",
                                        "player_message": "试帖", "history": ["玩家：请教"]}))
        self.assertEqual(exchanges[1][-1]["tool_result"], feedback)

    def test_http_local_only_and_no_redirect(self):
        with self.assertRaises(ValueError):
            ChatModel("http://example.test/v1", "model", "dummy")

        class Redirect(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                pass

            def do_POST(self):
                self.send_response(307)
                self.send_header("Location", "/unexpected")
                self.end_headers()

        with HTTPServer(("127.0.0.1", 0), Redirect) as server:
            thread = threading.Thread(target=server.handle_request, daemon=True)
            thread.start()
            model = ChatModel(f"http://127.0.0.1:{server.server_port}/v1", "mock-model", "test-key")
            turn = SimpleNamespace(quest_state="qualified", message="试帖", history=[])
            with self.assertRaises(ModelUnavailable):
                model.decide(turn, "教习", None, 1.0)
            thread.join(timeout=3)

    def test_slow_response_is_bounded(self):
        class SlowEndpoint(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                pass

            def do_POST(self):
                self.send_response(200)
                self.end_headers()
                for _ in range(6):
                    try:
                        self.wfile.write(b"a")
                        self.wfile.flush()
                    except OSError:
                        break
                    time.sleep(0.04)

        with HTTPServer(("127.0.0.1", 0), SlowEndpoint) as server:
            thread = threading.Thread(target=server.handle_request, daemon=True)
            thread.start()
            model = ChatModel(f"http://127.0.0.1:{server.server_port}", "mock-model", "test-key")
            turn = SimpleNamespace(quest_state="qualified", message="试帖", history=[])
            with self.assertRaises(TimeoutError):
                model.decide(turn, "教习", None, 0.08)
            thread.join(timeout=3)


if __name__ == "__main__":
    unittest.main()
