#!/usr/bin/env python3
"""Build and measure the bounded traversal/composition consumer on one CPU."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess

ROOT = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--compiler", default="ldc-1.43.0")
parser.add_argument("--dub", default="dub-dlang-baseline")
parser.add_argument("--output", type=Path, default=ROOT / "build/image-ranges-evidence.json")
args = parser.parse_args()
command = [args.dub, "build", "--root=tests/ranges", "--compiler=" + args.compiler,
           "--build=release"]
subprocess.run(command, cwd=ROOT, check=True)
cpu = min(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else None
run = [str(ROOT / "tests/ranges/imagery-ranges-consumer"), "--bench"]
if cpu is not None:
    run = ["taskset", "-c", str(cpu), *run]
result = subprocess.run(run, cwd=ROOT, check=True, capture_output=True, text=True)
report = json.loads(result.stdout)
files = [str(p.relative_to(ROOT)) for p in sorted((ROOT / "source/imagery").rglob("*.d"))]
files += ["tests/ranges/dub.sdl", "tests/ranges/dub.selections.json", "tests/ranges/source/app.d",
         "tests/ranges/source/bench.d", "tools/benchmark-image-ranges.py"]
report["identity"] = {
    "compiler": subprocess.check_output([args.compiler, "--version"], text=True),
    "dub": subprocess.check_output([args.dub, "--version"], text=True).strip(),
    "platform": platform.platform(),
    "cpu_affinity": cpu,
    "base_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT,
                                          text=True).strip(),
    "build_command": command,
    "run_command": run,
    "source_sha256": {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
                      for name in files},
}
if Path("/proc/cpuinfo").exists():
    report["identity"]["cpu_model"] = next((line.split(":", 1)[1].strip()
        for line in Path("/proc/cpuinfo").read_text().splitlines()
        if line.startswith("model name")), "unknown")
report["scope"] = {
    "data": "deterministic finite scalar fixtures; no color/NoData inference",
    "composition": "Gaussian sigma=1, normalized tone, fixed 2x scalar area reduction",
    "traversal": "512x512 float channel, interleaved layout with negative sample stride",
    "memory": "active logical pixel/scratch payload, not RSS; GC bytes measured per call",
    "checks": "exact composition outputs plus public scalar area reference <=1e-6; exact masked sums; zero traversal GC",
}
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.write_text(json.dumps(report, indent=2) + "\n")
print("IMAGE_RANGE_EVIDENCE=PASS", args.output)
