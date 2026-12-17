#!/usr/bin/env python3
"""Offline English ASR probe on synthetic public test phrases, with no phone input."""

import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

REVISION = "b24d6bd6b92ab2a0ef31e438b775662d495c0860"
CHECKS = {
    "earlybird.py": "97f189797f288a876adb97494ab14577fd8d35b9f435e9dc3f2ab9e39ff116a9",
    "earlybird.safetensors": "ef56c731f5270515e27f2fbd32a95b86b47b34874a58fccd1800d4f154695be2",
}
PHRASES = [
    "open the calculator", "open the clock", "scroll down", "scroll up", "go home",
    "please open the clock", "do not open the calculator", "send a message to my girlfriend on we chat",
    "look at the screen", "stop talking", "pause actions", "open the clock no open the calculator",
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Local sahilmahendrakar/Earlybird-29M checkout at " + REVISION)
    args = parser.parse_args()
    folder = args.folder.resolve()
    for name, sha in CHECKS.items():
        if hashlib.sha256((folder / name).read_bytes()).hexdigest() != sha:
            parser.error(f"Unexpected {name}. Check the revision before running.")
    os.environ["HF_HUB_OFFLINE"] = "1"
    import soundfile as sf
    spec = importlib.util.spec_from_file_location("earlybird", folder / "earlybird.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    model = module.Earlybird.from_pretrained(str(folder), threads=1)
    rows = []
    with tempfile.TemporaryDirectory() as work:
        wave = Path(work) / "phrase.wav"
        for phrase in PHRASES:
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i",
                            f"flite=text={phrase}:voice=slt", "-ar", "16000", "-ac", "1", str(wave)],
                           timeout=30, check=True)
            x, rate = sf.read(wave, dtype="float32")
            stream = model.stream()
            start = time.monotonic()
            partials = []
            for update in stream.feed(x):
                # Only the transcript and observed confidences. Never promote next-word guesses.
                confidence = min((float(score) for _, score in update.words), default=0)
                partials.append({"ms": round(update.time * 1000), "text": update.text, "confidence": confidence})
            final = stream.finish().text
            elapsed = round((time.monotonic() - start) * 1000)
            exact = re.sub("[^a-z ]", "", final.lower()).strip() == phrase
            rows.append({"phrase": phrase, "final": final, "exact": exact, "audio_ms": round(len(x) / rate * 1000),
                         "inference_ms": elapsed, "partials": partials})
    print(json.dumps({"model": "sahilmahendrakar/Earlybird-29M", "revision": REVISION,
                      "scope": "Linux CPU, 1 thread, synthetic flite slt English, mono 16 kHz. No device or network.",
                      "exact": sum(row["exact"] for row in rows), "total": len(rows), "rows": rows}, indent=2))


if __name__ == "__main__":
    main()
