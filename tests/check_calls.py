#!/usr/bin/env python3
# MIT License
#
# Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved.
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

"""Check a VCF against the synthetic truth set and enforce a floor.

The smoke run used to assert only that the pipeline exited 0, which it did
happily while calling essentially nothing. This turns it into a statement about
what was found.

Sites are matched on position, not on REF/ALT. An indel has several equally
valid left-alignments and a caller that picks a different one is not wrong, so
requiring allele equality would fail correct calls. The generator already keeps
variants out of homopolymers, which is where that ambiguity is worst.

This is a floor, not a benchmark. Real accuracy is measured by `make benchmark`
against GIAB; this only has to notice when a lane stops calling.
"""

from __future__ import annotations

import argparse
import gzip
import sys
from pathlib import Path


def read_vcf(path: Path, pass_only: bool) -> set[int]:
    opener = gzip.open if path.suffix == ".gz" else open
    sites: set[int] = set()
    with opener(path, "rt") as fh:                      # bgzf is valid gzip
        for line in fh:
            if line.startswith("#"):
                continue
            f = line.split("\t")
            if len(f) < 7:
                continue
            if pass_only and f[6] not in ("PASS", "."):
                continue
            sites.add(int(f[1]))
    return sites


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--called", required=True, type=Path)
    ap.add_argument("--truth", required=True, type=Path, nargs="+",
                    help="one file, or several to union -- a joint cohort should"
                         " carry the variants of every sample that went into it")
    ap.add_argument("--min-recall", type=float, default=0.90)
    ap.add_argument("--min-precision", type=float, default=0.80)
    ap.add_argument("--label", default="smoke")
    ap.add_argument("--all-records", action="store_true",
                    help="count filtered records too (default: PASS/. only)")
    args = ap.parse_args()

    for p in (args.called, *args.truth):
        if not p.is_file():
            print(f"check-calls: {p} not found", file=sys.stderr)
            return 2

    truth: set[int] = set()
    for p in args.truth:
        truth |= read_vcf(p, pass_only=False)
    called = read_vcf(args.called, pass_only=not args.all_records)
    if not truth:
        print("check-calls: truth set is empty, nothing to check", file=sys.stderr)
        return 2

    tp = len(truth & called)
    fn = len(truth - called)
    fp = len(called - truth)
    recall = tp / len(truth)
    precision = tp / len(called) if called else 0.0

    print(f"genomics-toolkit: {args.label} truth={len(truth)} called={len(called)} "
          f"TP={tp} FN={fn} FP={fp} "
          f"recall={recall:.3f} precision={precision:.3f}")

    bad = []
    if recall < args.min_recall:
        bad.append(f"recall {recall:.3f} < {args.min_recall}")
    if precision < args.min_precision:
        bad.append(f"precision {precision:.3f} < {args.min_precision}")
    if bad:
        print(f"genomics-toolkit: {args.label} FAILED - " + "; ".join(bad), file=sys.stderr)
        return 1

    print(f"genomics-toolkit: {args.label} [gate passed]")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
