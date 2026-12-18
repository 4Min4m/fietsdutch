"""Generate the short earcon WAV files in assets/sounds (run: python3 tool/gen_earcons.py)."""
import math
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parent.parent / "assets" / "sounds"


def tone(freq, ms, vol=0.5):
    n = int(RATE * ms / 1000)
    fade = int(RATE * 0.01)
    out = []
    for i in range(n):
        env = min(1.0, i / fade, (n - i) / fade)
        out.append(vol * env * math.sin(2 * math.pi * freq * i / RATE))
    return out


def gap(ms):
    return [0.0] * int(RATE * ms / 1000)


EARCONS = {
    # single press: pause / resume
    "pause": tone(660, 90) + gap(40) + tone(440, 120),
    "resume": tone(440, 90) + gap(40) + tone(660, 120),
    # double press: easy / skip (rising)
    "easy": tone(784, 70) + gap(30) + tone(1047, 110),
    # triple press: again (low)
    "again": tone(330, 110) + gap(40) + tone(262, 160),
    # new lesson chime
    "lesson": tone(523, 110) + tone(659, 110) + tone(784, 180),
    # review block
    "review": tone(659, 120) + gap(60) + tone(659, 120),
    # speech check: heard correctly (bright, rising)
    "correct": tone(880, 80) + tone(1319, 140),
    # speech check: almost (same pitch twice, mid)
    "almost": tone(698, 90) + gap(50) + tone(698, 90),
    # weak-items block (three low notes)
    "weak": tone(392, 110) + gap(40) + tone(392, 110) + gap(40) + tone(330, 180),
    # drill block (quick rising arpeggio)
    "drill": tone(523, 70) + tone(784, 70) + tone(1047, 70) + tone(1568, 120),
    # your turn to speak (soft, short)
    "turn": tone(1175, 45, vol=0.3),
    # end of session
    "end": tone(784, 150) + tone(659, 150) + tone(523, 300),
}

OUT.mkdir(parents=True, exist_ok=True)
for name, samples in EARCONS.items():
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(s * 32767)) for s in samples))
    print(name, len(samples) / RATE, "s")
