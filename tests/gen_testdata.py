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


def _callable_context(win: str) -> bool:
    """Skip low-complexity windows: an indel in a homopolymer has several equally
    valid representations, so a caller can be right and still not match truth."""
    if len(set(win)) < 3:
        return False
    run = best = 1
    for a, b in zip(win, win[1:]):
        run = run + 1 if a == b else 1
        best = max(best, run)
    return best <= 4


def variant_sites(rng: random.Random, ref: str, n: int, pad: int = 1000) -> list[int]:
    """Well-spaced sites, padded from the contig ends so every site has reads
    spanning it from both directions."""
    sites, pos = [], pad
    while pos < len(ref) - pad and len(sites) < n:
        if _callable_context(ref[pos - 10 : pos + 10]):
            sites.append(pos)
            pos += rng.randint(250, 900)
        else:
            pos += 25
    return sites


def make_variants(rng: random.Random, ref: str, n_snv: int, n_indel: int) -> list[dict]:
    sites = variant_sites(rng, ref, n_snv + n_indel)
    kinds = (["snv"] * n_snv + ["ins"] * (n_indel // 2)
             + ["del"] * (n_indel - n_indel // 2))[: len(sites)]
    rng.shuffle(kinds)
    out = []
    for pos, kind in zip(sites, kinds):
        base = ref[pos]
        if kind == "snv":
            out.append({"pos": pos, "ref": base,
                        "alt": rng.choice([b for b in BASES if b != base])})
        elif kind == "ins":
            ins = "".join(rng.choice(BASES) for _ in range(rng.randint(1, 5)))
            out.append({"pos": pos, "ref": base, "alt": base + ins})
        else:
            k = rng.randint(1, 5)
            out.append({"pos": pos, "ref": ref[pos : pos + 1 + k], "alt": base})
    return out


def sample_genotypes(rng: random.Random, variants: list[dict],
                     present: float, hom: float) -> list[str | None]:
    """None means the site is 0/0 for this sample. Samples therefore overlap
    partially, which is what makes joint genotyping across them non-trivial."""
    gts = []
    for _ in variants:
        if rng.random() > present:
            gts.append(None)
        else:
            gts.append("1/1" if rng.random() < hom else "0/1")
    return gts


def build_haplotype(ref: str, variants: list[dict], gts, hap: int) -> str:
    """Reads are drawn from these, not from the reference, so the variants are
    real signal rather than per-read noise. 1/1 sits on both haplotypes, 0/1
    only on the first."""
    out, last = [], 0
    for v, gt in zip(variants, gts):
        if gt is None or (gt == "0/1" and hap != 0):
            continue
        if v["pos"] < last:
            continue
        out.append(ref[last : v["pos"]])
        out.append(v["alt"])
        last = v["pos"] + len(v["ref"])
    out.append(ref[last:])
    return "".join(out)


def write_truth_vcf(path: Path, contig: str, ref_len: int, sample: str,
                    variants: list[dict], gts) -> int:
    n = 0
    with open(path, "w") as fh:
        fh.write("##fileformat=VCFv4.2\n")
        fh.write(f"##contig=<ID={contig},length={ref_len}>\n")
        fh.write('##FORMAT=<ID=GT,Number=1,Type=String,Description="Genotype">\n')
        fh.write(f"#CHROM\tPOS\tID\tREF\tALT\tQUAL\tFILTER\tINFO\tFORMAT\t{sample}\n")
        for v, gt in zip(variants, gts):
            if gt is None:
                continue
            fh.write(f"{contig}\t{v['pos'] + 1}\t.\t{v['ref']}\t{v['alt']}"
                     f"\t50\tPASS\t.\tGT\t{gt}\n")
            n += 1
    return n


def write_fastq(path: Path, records) -> None:
    # mtime=0: gzip otherwise stamps the clock into the header, so identical
    # data hashes differently run to run.
    with gzip.GzipFile(path, "wb", mtime=0) as gz:
        for name, seq, qual in records:
            gz.write(f"@{name}\n{seq}\n+\n{qual}\n".encode())


def long_reads(rng: random.Random, haps: list[str], n: int):
    for i in range(n):
        hap = haps[rng.randrange(len(haps))]
        ln = rng.randint(2000, 12000)
        start = rng.randint(0, max(0, len(hap) - ln))
        seq = hap[start : start + ln]
        if rng.random() < 0.5:
            seq = revcomp(seq)
        seq = mutate(rng, seq, err=0.05)
        yield f"lr{i}", seq, "5" * len(seq)


def short_pairs(rng: random.Random, haps: list[str], n: int, rl: int = 150, frag: int = 450):
    for i in range(n):
        hap = haps[rng.randrange(len(haps))]
        start = rng.randint(0, max(0, len(hap) - frag))
        frag_seq = hap[start : start + frag]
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
    ap.add_argument("--snvs", type=int, default=300)
    ap.add_argument("--indels", type=int, default=60)
    args = ap.parse_args()

    rng = random.Random(args.seed)
    out = Path(args.outdir)
    out.mkdir(parents=True, exist_ok=True)

    ref = make_reference(rng, args.length)
    with open(out / "ref.fa", "w") as fh:
        fh.write(">chr20 synthetic genomics-toolkit test contig\n")
        for i in range(0, len(ref), 60):
            fh.write(ref[i : i + 60] + "\n")

    variants = make_variants(rng, ref, args.snvs, args.indels)

    # Three samples over one shared variant set, each carrying a different
    # subset. Reads are drawn from that sample's haplotypes, so a caller has
    # something real to find and the truth VCF says what it should have found.
    counts = {}
    for sample, platform in (("sampleA", "ont"), ("sampleB", "ilmn"), ("sampleC", "ilmn")):
        gts = sample_genotypes(rng, variants, present=0.8, hom=0.4)
        haps = [build_haplotype(ref, variants, gts, h) for h in (0, 1)]
        counts[sample] = write_truth_vcf(out / f"{sample}.truth.vcf", "chr20",
                                         len(ref), sample, variants, gts)
        if platform == "ont":
            write_fastq(out / f"{sample}.fastq.gz", long_reads(rng, haps, args.long_reads))
        else:
            r1s, r2s = [], []
            for a, b in short_pairs(rng, haps, args.short_pairs):
                r1s.append(a)
                r2s.append(b)
            write_fastq(out / f"{sample}_R1.fastq.gz", r1s)
            write_fastq(out / f"{sample}_R2.fastq.gz", r2s)

    (out / "samplesheet_lr.csv").write_text(
        "sample,platform,fastq_1,fastq_2,bed\n"
        f"sampleA,ont,{(out / 'sampleA.fastq.gz').resolve()},,\n"
    )
    # Two short-read samples: --joint needs 2+, so one sample made the joint
    # lane unreachable from the synthetic data entirely.
    (out / "samplesheet_sr.csv").write_text(
        "sample,platform,fastq_1,fastq_2,bed\n"
        + "".join(
            f"{s},ilmn,{(out / f'{s}_R1.fastq.gz').resolve()},"
            f"{(out / f'{s}_R2.fastq.gz').resolve()},\n"
            for s in ("sampleB", "sampleC")
        )
    )

    print(f"wrote test data to {out.resolve()} "
          f"({args.length/1000:.0f} kb ref, {args.long_reads} long reads, "
          f"{args.short_pairs} pairs)")
    print("  truth variants: " + ", ".join(f"{s}={n}" for s, n in counts.items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
