#!/usr/bin/env python3
"""Check complete --browser-test logs against tasks.tsv and compare measured outcomes."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path


def check_run(path, reference):
    rows = []
    for line in path.read_text().splitlines():
        # CLI also prints the overall score and a private report path.
        if line.startswith("{"):
            rows.append(json.loads(line))
    ids = [row["id"] for row in rows]
    if ids not in [list(range(1, 51)), list(range(51, 101)), list(range(1, 101)),
                   [1, 5, 8, 9, 25, 40]]:
        raise ValueError("Missing, duplicated or out-of-order cases")

    for row in rows:
        number = row["id"]
        category, phrase, plan = reference[number - 1]
        status = row["status"]
        expected = json.loads(plan)
        if (row["category"], row["input"], row["expected"]) != (category, phrase, expected):
            raise ValueError(f"Different test set at row {number}")
        if status not in {"pass", "mismatch", "invalid", "error", "failed", "blocked", "skipped", "refused"}:
            raise ValueError(f"Unknown status at row {number}")
        time = row["executionMS"]
        for ms in (time, row["planningMS"]):
            if not math.isfinite(ms) or ms < 0:
                raise ValueError(f"Invalid timing at row {number}")
        if (category == "desktop") != (status == "skipped"):
            raise ValueError(f"Unexpected skip or desktop test at row {number}")
        if status == "refused" and (category != "reject" or row["actual"]):
            raise ValueError(f"Incorrect refusal at row {number}")
        if status == "pass" and (time <= 0 or not row["detail"] or category in ("reject", "desktop")):
            raise ValueError(f"No browser evidence for pass at row {number}")
        if time and (row["actual"] != expected or category in ("reject", "desktop")
                     or status not in ("pass", "failed", "blocked")):
            raise ValueError(f"Unexpected dispatch at row {number}")
    return rows


def timing(label, series):
    values = sorted(x for x in series if x > 0)
    if values:
        p50, p95, worst = [values[math.ceil(p * len(values)) - 1] for p in (0.50, 0.95, 1)]
        print(f"  {label} n={len(values)} p50 {p50:.1f} p95 {p95:.1f} worst {worst:.1f} ms")


def summarize(path, reference):
    rows = check_run(path, reference)
    web = [r for r in rows if r["category"] not in ("reject", "desktop")]
    rejects = Counter(r["status"] for r in rows if r["category"] == "reject")
    misses = [r["id"] for r in web if r["status"] != "pass"]
    print(f"{path.name} verified {len(web)-len(misses)}/{len(web)} misses {misses}")
    if rejects:
        print("  no-action cases", dict(rejects))
    timing("plan", [r["planningMS"] for r in web])
    timing("execution", [r["executionMS"] for r in web])
    timing("combined", [r["planningMS"] + r["executionMS"] for r in web if r["executionMS"]])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    corpus = Path(__file__).resolve().parents[1] / "Benchmarks" / "tasks.tsv"
    reference = [line.split("\t") for line in corpus.read_text().splitlines()]
    for path in args.logs:
        try:
            summarize(path, reference)
        except (OSError, KeyError, TypeError, ValueError, IndexError) as error:
            parser.error(f"{path.name} {error}")


if __name__ == "__main__":
    main()
