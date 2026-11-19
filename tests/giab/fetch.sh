#!/usr/bin/env bash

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

# Fetch a real GIAB benchmark case for one platform.
#
#   tests/giab/fetch.sh [ilmn|ont|hifi] [outdir]
#
# All three use HG003, so the lanes are measured on the same sample.
#
#   ilmn  DeepVariant's published chr20 subset (NovaSeq PCR-free 35x). Whole
#         chr20, ~2GB -- enough for a publishable concordance number.
#   ont   Clair3's quick-demo subset. Only chr20:100000-300000, so this is a
#         smoke-level accuracy check rather than a publishable figure, but it
#         is real reads against real truth.
#   hifi  same, PacBio HiFi.
#
# Reads are converted back to FASTQ on purpose. The published BAMs were aligned
# by someone else; feeding our own aligner the reads is what makes this a test
# of the genomics-toolkit lane rather than of their alignment.
set -euo pipefail

PLATFORM="${1:-ilmn}"
OUT="${2:-$(cd "$(dirname "$0")" && pwd)/data-${PLATFORM}}"
# Asking the CLI rather than hardcoding a tag: a literal default here went stale
# at the 0.1.0 -> 26.11 bump and only kept working on machines where the old
# image happened to still be lying around.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${GENOMICS_TOOLKIT_IMAGE:-$("${ROOT}/genomics-toolkit" image ref --target full)}"

case "${PLATFORM}" in
    ilmn|ont|hifi) ;;
    *) echo "usage: $0 [ilmn|ont|hifi] [outdir]" >&2; exit 2 ;;
esac

mkdir -p "${OUT}"
cd "${OUT}"

# Run htslib tools from the genomics-toolkit image so this needs nothing installed.
# Inside that image they are already on PATH.
if [[ -n "${GENOMICS_TOOLKIT_IN_CONTAINER:-}" ]]; then
    sam() { bash -c "$*"; }
else
    sam() { docker run --rm -v "${OUT}:${OUT}" -w "${OUT}" "${IMAGE}" bash -lc "$*"; }
fi

# bio8.cs.hku.hk answers curl's default user agent with 403 but serves wget.
get() { # url, dest
    if [[ -s "$2" ]]; then echo "  have $2"; return; fi
    echo "  fetching $2"
    wget -q -O "$2.part" "$1"
    mv "$2.part" "$2"
}

if [[ "${PLATFORM}" == "ilmn" ]]; then
    DV=https://storage.googleapis.com/deepvariant/case-study-testdata
    GIAB=https://ftp-trace.ncbi.nlm.nih.gov/ReferenceSamples/giab/release/AshkenazimTrio/HG003_NA24149_father/NISTv4.2.1/GRCh38
    REF_URL=https://ftp.ncbi.nlm.nih.gov/genomes/all/GCA/000/001/405/GCA_000001405.15_GRCh38/seqs_for_alignment_pipelines.ucsc_ids/GCA_000001405.15_GRCh38_no_alt_analysis_set.fna.gz
    BAM=HG003.novaseq.pcr-free.35x.dedup.grch38_no_alt.chr20.bam
    REGION=chr20
    PAIRED=1

    echo "== reference (chr20) =="
    if [[ ! -s chr20.fa ]]; then
        get "${REF_URL}" GRCh38_no_alt.fna.gz
        sam "zcat GRCh38_no_alt.fna.gz > GRCh38_no_alt.fa && samtools faidx GRCh38_no_alt.fa && samtools faidx GRCh38_no_alt.fa chr20 > chr20.fa"
        rm -f GRCh38_no_alt.fa GRCh38_no_alt.fa.fai GRCh38_no_alt.fna.gz
    fi
    echo "== reads =="
    get "${DV}/${BAM}"     "${BAM}"
    get "${DV}/${BAM}.bai" "${BAM}.bai"
    echo "== truth =="
    get "${GIAB}/HG003_GRCh38_1_22_v4.2.1_benchmark.vcf.gz"             raw_truth.vcf.gz
    get "${GIAB}/HG003_GRCh38_1_22_v4.2.1_benchmark.vcf.gz.tbi"         raw_truth.vcf.gz.tbi
    get "${GIAB}/HG003_GRCh38_1_22_v4.2.1_benchmark_noinconsistent.bed" raw_truth.bed
else
    # Clair3's quick demo: HG003, chr20:100000-300000, with matching truth.
    B=http://www.bio8.cs.hku.hk/clair3/demo/quick_demo/${PLATFORM}
    BAM=HG003_chr20_demo.bam
    REGION="chr20:100000-300000"
    PAIRED=0

    echo "== reference (chr20) =="
    get "${B}/GRCh38_no_alt_chr20.fa"     chr20.fa
    get "${B}/GRCh38_no_alt_chr20.fa.fai" chr20.fa.fai
    echo "== reads =="
    get "${B}/${BAM}"     "${BAM}"
    get "${B}/${BAM}.bai" "${BAM}.bai"
    echo "== truth =="
    get "${B}/HG003_GRCh38_chr20_v4.2.1_benchmark.vcf.gz"                raw_truth.vcf.gz
    get "${B}/HG003_GRCh38_chr20_v4.2.1_benchmark.vcf.gz.tbi"            raw_truth.vcf.gz.tbi
    get "${B}/HG003_GRCh38_chr20_v4.2.1_benchmark_noinconsistent.bed"    raw_truth.bed
fi

sam "samtools faidx chr20.fa"

echo "== BAM -> FASTQ (${REGION}) =="
if [[ ! -s HG003_R1.fastq.gz ]]; then
    # -F 0x900 drops secondary/supplementary so each fragment appears once.
    # Region filtering has to happen in `view`; `samtools fastq` takes no region.
    if [[ "${PAIRED}" == "1" ]]; then
        sam "samtools view -u -F 0x900 ${BAM} ${REGION} \
             | samtools collate -u -O - /tmp/collate.\$\$ \
             | samtools fastq -1 HG003_R1.fastq.gz -2 HG003_R2.fastq.gz -0 /dev/null -s /dev/null -n -"
    else
        sam "samtools view -u -F 0x900 ${BAM} ${REGION} \
             | samtools fastq -n - | gzip -c > HG003_R1.fastq.gz"
    fi
fi

echo "== truth, clamped to ${REGION} =="
# The demo BAM covers a slice of chr20 while the truth set covers all of it.
# Confident regions outside the slice would otherwise be counted as misses.
CHROM="${REGION%%:*}"
if [[ "${REGION}" == *:* ]]; then
    SPAN="${REGION#*:}"; LO="${SPAN%%-*}"; HI="${SPAN##*-}"
else
    LO=0; HI=$(awk -v c="${CHROM}" '$1==c{print $2}' chr20.fa.fai)
fi

awk -v c="${CHROM}" -v lo="${LO}" -v hi="${HI}" 'BEGIN{OFS="\t"}
     $1==c && $3>lo && $2<hi { s=($2>lo?$2:lo); e=($3<hi?$3:hi); if(e>s) print $1,s,e }' \
    raw_truth.bed > truth.bed
sam "bcftools view -r ${REGION} -Oz -o truth.vcf.gz raw_truth.vcf.gz && tabix -f -p vcf truth.vcf.gz"

if [[ "${PAIRED}" == "1" ]]; then
    FQ2="${OUT}/HG003_R2.fastq.gz"
else
    FQ2=""
fi
cat > samplesheet.csv <<CSV
sample,platform,fastq_1,fastq_2,bam,bed
HG003,${PLATFORM},${OUT}/HG003_R1.fastq.gz,${FQ2},,
CSV

echo
echo "ready in ${OUT}  (platform=${PLATFORM}, region=${REGION}):"
ls -lh chr20.fa HG003_R1.fastq.gz truth.vcf.gz truth.bed 2>/dev/null | awk '{printf "  %-22s %s\n", $9, $5}'
echo "  truth records: $(sam 'zcat truth.vcf.gz | grep -vc "^#"' | tr -d '\r')"
echo "  confident bp : $(awk '{s+=$3-$2} END{printf "%.3f Mb", s/1e6}' truth.bed)"
echo
if [[ "${PLATFORM}" == "ilmn" ]]; then LANE=germline-sr; else LANE=germline-lr; fi
echo "run:  ./genomics-toolkit ${LANE} --input ${OUT}/samplesheet.csv --fasta ${OUT}/chr20.fa \\"
echo "        --truth-vcf ${OUT}/truth.vcf.gz --truth-bed ${OUT}/truth.bed --outdir <dir>"
