#!/usr/bin/env python3
"""Compare saved WhisperMouse --tasks logs without loading a model or executing plans.

    python3 scripts/task-report.py .bench/tasks/*.log
    python3 scripts/task-report.py --common --brief first.log second.log

Each file represents one run. A partial run contributes only its observed cases.
"""
import argparse
import json
import math
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Optional, Tuple


@dataclass(frozen=True)
class Score:
    id: int
    category: str
    phrase: str
    expected: Tuple[str, ...]
    raw: Optional[Tuple[str, ...]]
    passed: bool
    invalid: bool
    error: bool
    ms: Optional[float]

    @property
    def case(self):
        return self.id, self.category, self.phrase, self.expected


def plan(encoded):
    steps = json.loads(encoded)
    if not isinstance(steps, list) or not all(isinstance(s, str) for s in steps):
        raise ValueError("expected an array of strings")
    return tuple(steps)


def decode(data):
    if not isinstance(data, dict) or type(data["id"]) is not int or data["id"] < 1:
        raise ValueError("invalid task ID")
    if type(data["passed"]) is not bool or not all(
        isinstance(data[field], str) for field in ("input", "category", "actual", "expected")
    ):
        raise ValueError("invalid TaskScore fields")
    expected = plan(data["expected"])
    output = data["actual"].strip()
    invalid, error = output.startswith("Invalid"), output.startswith("Error")
    raw = None
    if invalid:
        # A validator rejection preserves the proposed array after the prefix.
        # An encoding failure such as "Invalid JSON" has no recoverable proposal.
        try:
            raw = plan(output[len("Invalid"):].strip())
        except ValueError:
            pass
    elif not error:
        raw = plan(output)
    if data["passed"] != (not invalid and not error and raw == expected):
        raise ValueError("inconsistent validation result")
    ms = data.get("ms")
    if type(ms) not in (int, float) or not math.isfinite(ms) or ms < 0:
        ms = None
    return Score(data["id"], data["category"], data["input"], expected, raw,
                 data["passed"], invalid, error, ms)


def read_log(path):
    rows = {}
    footer = None
    with path.open("rb") as stream:
        for line_no, line in enumerate(stream, 1):
            try:
                text = line.decode("utf-8-sig").strip()
                if not text.startswith("{"):
                    match = re.match(r"(\d+)/(\d+) passed\b", text)
                    if match:
                        footer = tuple(map(int, match.groups()))
                    continue  # Headers, runtime diagnostics and the Markdown report path.
                data = json.loads(text)
                if isinstance(data, dict) and not data.keys() & {"id", "expected", "actual"}:
                    continue  # Optional JSON metadata.
                row = decode(data)
                if row.id in rows:
                    raise ValueError("duplicate task ID, keeping first occurrence")
                rows[row.id] = row
            except (ValueError, KeyError, TypeError, RecursionError, OverflowError) as exc:
                print(f"{path}:{line_no}: skipped row ({exc})", file=sys.stderr)
    result = list(rows.values())
    if footer and footer != (sum(r.passed for r in result), len(result)):
        print(f"{path}: summary disagrees with parsed rows", file=sys.stderr)
    # Published JSONL samples omit the CLI summary and private report path.
    return result, footer is not None or set(rows) == set(range(1, 101))


def line(label, rows):
    n = len(rows)
    raw = sum(r.raw == r.expected for r in rows)
    passed = sum(r.passed for r in rows)
    times = sorted(r.ms for r in rows if r.ms is not None)
    latency = " ".join(
        f"{times[math.ceil(q * len(times)) - 1]:8.1f}" if times else f"{'-':>8}"
        for q in (0.50, 0.95, 1.0)
    )
    print(f"{label:<16} {n:4} {raw:4} {raw/n:7.1%} {passed:5} {passed/n:7.1%} "
          f"{sum(r.invalid for r in rows):7} {sum(r.error for r in rows):6} "
          f"{len(times):5} {latency}")


def report(path, rows, footer, brief):
    print(f"\n{path}" + ("" if footer else "  (no footer, possibly partial)"))
    print("Category            n  Raw   Exact  Pass   Exact Invalid Errors Timed"
          "      p50      p95      max")
    line("All", rows)
    if not brief:
        for category in sorted({r.category for r in rows}):
            line(ascii(category)[1:-1], [r for r in rows if r.category == category])
    negatives = [r for r in rows if not r.expected]
    refusals = sum(r.raw == () for r in negatives)
    blocks = sum(r.invalid and bool(r.raw) for r in negatives)
    unsafe = sum(not r.invalid and bool(r.raw) for r in negatives)
    unknown = sum(r.raw is None for r in negatives)
    if negatives:
        print(f"No-action cases protected {refusals + blocks}/{len(negatives)} | "
              f"model refused {refusals} | validator blocked {blocks} | "
              f"false activations {unsafe} | no proposal {unknown}")
    else:
        print("No-action cases absent from this sample.")
    rejected = [r.id for r in rows if r.invalid and r.raw == r.expected]
    print(f"Correct proposals rejected {len(rejected)}" +
          (f" (IDs {', '.join(map(str, rejected))})" if rejected and not brief else ""))


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("logs", nargs="+", type=Path)
    parser.add_argument("--common", action="store_true",
                        help="compare only identical cases present in every readable run")
    parser.add_argument("--brief", action="store_true", help="omit per-category details")
    args = parser.parse_args()
    runs = []
    for path in args.logs:
        try:
            rows, footer = read_log(path)
        except OSError as exc:
            print(exc, file=sys.stderr)
            continue
        if not rows:
            print(f"{path}: no task scores, skipping", file=sys.stderr)
            continue
        runs.append((path, rows, footer))
    if not runs:
        parser.error("no usable --tasks rows")
    if args.common:
        common = set.intersection(*({r.case for r in rows} for _, rows, _ in runs))
        if not common:
            parser.error("no identical cases across runs")
        print(f"Matched {len(common)} common cases.")
    for path, rows, footer in runs:
        if args.common:
            rows = [r for r in rows if r.case in common]
        report(path, rows, footer, args.brief)
    print("\nRaw counts exact proposals before validation. Pass counts exact validated plans.")
    print("Times in ms use nearest ranks and include failures. No desktop actions were tested.")


if __name__ == "__main__":
    main()
