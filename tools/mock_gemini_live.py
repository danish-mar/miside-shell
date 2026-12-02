#!/usr/bin/env python3
"""Minimal stand-in for the Gemini Live WebSocket endpoint, for testing MitaLive without an API key.

  python3 tools/mock_gemini_live.py [port] [logfile]

Speaks just enough of BidiGenerateContent: setup -> setupComplete, text in -> scripted reply (audio + transcription +
optional toolCall), audio in -> logged. Every client JSON message is appended to the logfile, one per line.
Hand-rolled RFC 6455 (no dependencies). Replies go out as BINARY frames, like the real service does.
"""
import base64, hashlib, json, math, socket, struct, sys, threading, time

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
LOG = sys.argv[2] if len(sys.argv) > 2 else "/tmp/mock_gemini_live.log"
GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def recv_exact(conn, n):
    buf = b""
    while len(buf) < n:
        chunk = conn.recv(n - len(buf))
        if not chunk:
            raise ConnectionError
        buf += chunk
    return buf


def read_frame(conn):
    b1, b2 = recv_exact(conn, 2)
    op, ln = b1 & 0x0F, b2 & 0x7F
    if ln == 126:
        ln = struct.unpack(">H", recv_exact(conn, 2))[0]
    elif ln == 127:
        ln = struct.unpack(">Q", recv_exact(conn, 8))[0]
    mask = recv_exact(conn, 4) if b2 & 0x80 else b""
    data = recv_exact(conn, ln)
    if mask:
        data = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
    return op, data


def send_frame(conn, payload: bytes, op=2):
    head = bytes([0x80 | op])
    n = len(payload)
    if n < 126:
        head += bytes([n])
    elif n < 65536:
        head += bytes([126]) + struct.pack(">H", n)
    else:
        head += bytes([127]) + struct.pack(">Q", n)
    conn.sendall(head + payload)


def send_json(conn, obj, op=2):
    send_frame(conn, json.dumps(obj).encode(), op)


def tone_b64(seconds=0.5, hz=300.0):
    n = int(24000 * seconds)
    pcm = b"".join(struct.pack("<h", int(9000 * math.sin(2 * math.pi * hz * i / 24000) * (0.5 + 0.5 * math.sin(i / 1500)))) for i in range(n))
    return base64.b64encode(pcm).decode()


def speak(conn, text, last=False, hz=300.0):
    send_json(conn, {"serverContent": {"modelTurn": {"parts": [{"inlineData": {"mimeType": "audio/pcm;rate=24000", "data": tone_b64(0.5, hz)}}]}}})
    send_json(conn, {"serverContent": {"outputTranscription": {"text": text}}})
    if last:
        send_json(conn, {"serverContent": {"generationComplete": True}})
        send_json(conn, {"serverContent": {"turnComplete": True}})


SCRIPTS = {
    "coffee": ("make_coffee", {}),
    "state": ("get_house_state", {}),
    "remember": ("remember", {"fact": "The player likes oat milk"}),
    "night": ("set_atmosphere", {"mode": "night"}),
    "come": ("come_to_me", {}),
    "walk": ("walk_to", {"place": "window"}),
    "snack": ("get_snack", {}),
    "smile": ("emote", {"emotion": "happy", "seconds": 3}),
    "curtain": ("curtains", {"action": "close", "where": "living_room"}),
    "follow": ("follow_me", {"enabled": True}),
    "stop": ("stop_current_task", {}),
}


def handle(conn):
    pending = {}
    with open(LOG, "a") as log:
        while True:
            try:
                op, data = read_frame(conn)
            except (ConnectionError, OSError):
                return
            if op == 8:
                return
            if op == 9:
                send_frame(conn, data, 10)
                continue
            if op not in (1, 2):
                continue
            msg = json.loads(data.decode())
            log.write(json.dumps(msg) + "\n")
            log.flush()
            if "setup" in msg:
                send_json(conn, {"setupComplete": {}})
                send_json(conn, {"sessionResumptionUpdate": {"newHandle": "handle-123", "resumable": True}})
            text = None
            if "clientContent" in msg:
                turns = msg["clientContent"].get("turns", [])
                text = " ".join(p.get("text", "") for t in turns for p in t.get("parts", []))
            elif "realtimeInput" in msg and "text" in msg["realtimeInput"]:
                text = msg["realtimeInput"]["text"]
            if text is not None:
                send_json(conn, {"serverContent": {"inputTranscription": {"text": text}}})
                hit = next((k for k in SCRIPTS if k in text.lower()), None)
                speak(conn, "Okay, " + (hit or "hello") + "! ")
                if hit:
                    name, args = SCRIPTS[hit]
                    cid = "call-%d" % int(time.time() * 1000)
                    pending[cid] = name
                    send_json(conn, {"toolCall": {"functionCalls": [{"id": cid, "name": name, "args": args}]}})
                else:
                    speak(conn, "Nice to see you.", last=True)
            if "toolResponse" in msg:
                for fr in msg["toolResponse"].get("functionResponses", []):
                    pending.pop(fr.get("id"), None)
                speak(conn, "All done.", last=True, hz=420.0)
            if "realtimeInput" in msg and "audio" in msg["realtimeInput"]:
                pass  # logged above


def serve():
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", PORT))
    srv.listen(4)
    print("mock gemini live on ws://127.0.0.1:%d  log=%s" % (PORT, LOG), flush=True)
    while True:
        conn, _ = srv.accept()
        req = b""
        while b"\r\n\r\n" not in req:
            req += conn.recv(4096)
        key = [l.split(b":", 1)[1].strip() for l in req.split(b"\r\n") if l.lower().startswith(b"sec-websocket-key")][0]
        acc = base64.b64encode(hashlib.sha1(key + GUID.encode()).digest())
        conn.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + acc + b"\r\n\r\n")
        threading.Thread(target=handle, args=(conn,), daemon=True).start()


if __name__ == "__main__":
    serve()
