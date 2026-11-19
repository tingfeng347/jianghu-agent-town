"""Small framed-JSON protocol shared by the local Mock and smoke runner."""
import json
import struct

MAX_FRAME = 64 * 1024


def read_exact(sock, length):
    data = bytearray()
    while len(data) < length:
        chunk = sock.recv(length - len(data))
        if not chunk:
            raise EOFError("Peer closed before a full frame arrived")
        data.extend(chunk)
    return bytes(data)


def read_frame(sock):
    length, = struct.unpack("!I", read_exact(sock, 4))
    if not 0 < length <= MAX_FRAME:
        raise ValueError("Invalid frame length")
    return json.loads(read_exact(sock, length).decode("utf-8"))


def write_frame(sock, message):
    data = json.dumps(message, ensure_ascii=False).encode("utf-8")
    if not 0 < len(data) <= MAX_FRAME:
        raise ValueError("Invalid frame length")
    sock.sendall(struct.pack("!I", len(data)) + data)
