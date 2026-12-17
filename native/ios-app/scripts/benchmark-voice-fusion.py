#!/usr/bin/env python3
"""Repeated synthetic measurements of the iPhone voice loop. No device, account or network."""
import argparse
import json
import math
from pathlib import Path
import re
import statistics
import subprocess
import sys

CORE = Path(__file__).resolve().parents[2] / "ios" / "SatoCore"
CASES = [
    "testSlowSourceIsOffTheCriticalPathForOneValidatedLook",
    "testStableGroupedResultAvoidsTheFixedTapPause",
    "testVoiceFollowTimingOnAnAlreadyChangedPage",
]
FIELDS = {
    "ordinary_look": r"ordinary look (\d+) ms",
    "prepared_look": r"after read-ahead (\d+) ms",
    "stable_keypad": r"Mock stable keypad round trip (\d+) ms",
    "changed_page": r"Mock changed layout round trip (\d+) ms",
}


def run(args, index):
    if args.linux_xctest:
        command = [str(args.linux_xctest.resolve()), ",".join("SatoCoreTests.VoiceFusionTests/" + case for case in CASES)]
    else:
        command = ["swift", "test", "--package-path", str(CORE), "--filter", "|".join(CASES)]
        if index:
            command.append("--skip-build")
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=600)
    if result.returncode:
        raise RuntimeError(result.stdout[-2200:])
    sample = {}
    for name, pattern in FIELDS.items():
        hits = re.findall(pattern, result.stdout)
        if len(hits) != 1:
            raise RuntimeError(f"Expected one measurement for {name}, got {len(hits)}")
        sample[name] = int(hits[0])
    return sample


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", default=20, type=int)
    parser.add_argument("--linux-xctest", type=Path, help="Reuse an already built Linux test binary")
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error("rounds must be positive")
    samples, errors = [], []
    for index in range(args.rounds):
        try:
            samples.append(run(args, index))
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            errors.append({"round": index + 1, "detail": str(error)})
    summary = {}
    if samples:
        for field in FIELDS:
            values = sorted(sample[field] for sample in samples)
            summary[field] = {"median_ms": statistics.median(values), "p95_ms": values[math.ceil(.95 * len(values)) - 1]}
    print(json.dumps({
        "scope": "FakeWDA and fake input delivery. Tree delay is 120 ms for the two look cases and 45 ms for the grouped keypad case. Prepared look excludes read-ahead. No audio, network or hardware timing.",
        "rounds": args.rounds, "errors": errors, "summary": summary, "samples_ms": samples,
    }, indent=2))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
