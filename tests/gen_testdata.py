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

"""
Generate a tiny, fully synthetic genomics dataset so the pipeline can be smoke
tested without downloading GRCh38 or any controlled-access data.

Produces, under tests/data/:
    ref.fa                synthetic 200 kb "chr20"
    sampleA.fastq.gz      ~2000 noisy long reads
    sampleB_R1/R2.fastq.gz  paired short reads
    samplesheet_lr.csv / samplesheet_sr.csv
"""

from __future__ import annotations

import argparse
import gzip
import random
from pathlib import Path

BASES = "ACGT"


def make_reference(rng: random.Random, length: int) -> str:
    # Mix of random sequence and tandem repeats so the aligner has something
    # non-trivial to do (repeats are where mapping quality actually matters).
    chunks, pos = [], 0
    while pos < length:
        if rng.random() < 0.15:
            unit = "".join(rng.choice(BASES) for _ in range(rng.randint(2, 6)))
            block = (unit * rng.randint(20, 60))[: rng.randint(100, 400)]
        else:
            block = "".join(rng.choice(BASES) for _ in range(rng.randint(500, 2000)))
        chunks.append(block)
        pos += len(block)
    return "".join(chunks)[:length]


def revcomp(s: str) -> str:
    return s.translate(str.maketrans("ACGT", "TGCA"))[::-1]


def mutate(rng: random.Random, seq: str, err: float) -> str:
    out = []
    for b in seq:
        r = rng.random()
        if r < err * 0.6:
            out.append(rng.choice(BASES))          # substitution
        elif r < err * 0.8:
            continue                                # deletion
        elif r < err:
            out.append(b + rng.choice(BASES))       # insertion
        else:
            out.append(b)
    return "".join(out)


def write_fastq(path: Path, records) -> None:
    with gzip.open(path, "wt") as fh:
        for name, seq, qual in records:
            fh.write(f"@{name}\n{seq}\n+\n{qual}\n")


def long_reads(rng: random.Random, ref: str, n: int):
    for i in range(n):
        ln = rng.randint(2000, 12000)
        start = rng.randint(0, max(0, len(ref) - ln))
        seq = ref[start : start + ln]
        if rng.random() < 0.5:
            seq = revcomp(seq)
        seq = mutate(rng, seq, err=0.05)
        yield f"lr{i}", seq, "5" * len(seq)


def short_pairs(rng: random.Random, ref: str, n: int, rl: int = 150, frag: int = 450):
    for i in range(n):
        start = rng.randint(0, max(0, len(ref) - frag))
        frag_seq = ref[start : start + frag]
        r1 = mutate(rng, frag_seq[:rl], err=0.002)
        r2 = mutate(rng, revcomp(frag_seq[-rl:]), err=0.002)
        yield (f"sr{i}", r1, "I" * len(r1)), (f"sr{i}", r2, "I" * len(r2))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--outdir", default="tests/data")
    ap.add_argument("--length", type=int, default=200_000)
    ap.add_argument("--long-reads", type=int, default=2000)
    ap.add_argument("--short-pairs", type=int, default=20_000)
    ap.add_argument("--seed", type=int, default=20261023)
    args = ap.parse_args()

    rng = random.Random(args.seed)
    out = Path(args.outdir)
    out.mkdir(parents=True, exist_ok=True)

    ref = make_reference(rng, args.length)
    with open(out / "ref.fa", "w") as fh:
        fh.write(">chr20 synthetic genomics-toolkit test contig\n")
        for i in range(0, len(ref), 60):
            fh.write(ref[i : i + 60] + "\n")

    write_fastq(out / "sampleA.fastq.gz", long_reads(rng, ref, args.long_reads))

    r1s, r2s = [], []
    for a, b in short_pairs(rng, ref, args.short_pairs):
        r1s.append(a)
        r2s.append(b)
    write_fastq(out / "sampleB_R1.fastq.gz", r1s)
    write_fastq(out / "sampleB_R2.fastq.gz", r2s)

    (out / "samplesheet_lr.csv").write_text(
        "sample,platform,fastq_1,fastq_2,bed\n"
        f"sampleA,ont,{(out / 'sampleA.fastq.gz').resolve()},,\n"
    )
    (out / "samplesheet_sr.csv").write_text(
        "sample,platform,fastq_1,fastq_2,bed\n"
        f"sampleB,ilmn,{(out / 'sampleB_R1.fastq.gz').resolve()},{(out / 'sampleB_R2.fastq.gz').resolve()},\n"
    )

    print(f"wrote test data to {out.resolve()} "
          f"({args.length/1000:.0f} kb ref, {args.long_reads} long reads, {args.short_pairs} pairs)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
