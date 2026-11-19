"""Offline stand-in for the Agent service used to verify local wiring."""
import argparse
from socketserver import BaseRequestHandler, TCPServer

from framing import read_frame, write_frame


class ProbeHandler(BaseRequestHandler):
    def handle(self):
        self.request.settimeout(2)
        try:
            message = read_frame(self.request)
            if isinstance(message, dict) and message.get("op") == "probe":
                request_id = message.get("id")
                if isinstance(request_id, str) and 0 < len(request_id) <= 64:
                    write_frame(self.request, {
                        "id": request_id,
                        "reply": "山门通信正常。",
                    })
        except (EOFError, OSError, ValueError):
            return


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=17861)
    options = parser.parse_args()
    with TCPServer(("127.0.0.1", options.port), ProbeHandler) as server:
        print(server.server_address[1], flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
