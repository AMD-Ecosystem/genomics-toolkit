#!/usr/bin/env bash
# Fetch a real GIAB benchmark case: HG003 chr20, Illumina NovaSeq PCR-free 35x.
#
# Why HG003 and not HG002: the chr20 read subset that DeepVariant publishes for
# its case studies is HG003, and a matching GIAB v4.2.1 truth set exists. Using
# a published subset keeps the download at ~2GB instead of re-deriving one from
# a whole-genome BAM.
#
# Reads are converted back to FASTQ on purpose. The published BAM was aligned
# with BWA; feeding our own aligner the reads is what makes this a test of the
# rocbio lane rather than of someone else's alignment.
#
#   tests/giab/fetch.sh [outdir]      default: tests/giab/data
set -euo pipefail

OUT="${1:-$(cd "$(dirname "$0")" && pwd)/data}"
IMAGE="${ROCBIO_IMAGE:-rocm/rocbio:0.1.0-rocm10.0}"
REGION="${GIAB_REGION:-chr20}"

DV=https://storage.googleapis.com/deepvariant/case-study-testdata
GIAB=https://ftp-trace.ncbi.nlm.nih.gov/ReferenceSamples/giab/release/AshkenazimTrio/HG003_NA24149_father/NISTv4.2.1/GRCh38
REF_URL=https://ftp.ncbi.nlm.nih.gov/genomes/all/GCA/000/001/405/GCA_000001405.15_GRCh38/seqs_for_alignment_pipelines.ucsc_ids/GCA_000001405.15_GRCh38_no_alt_analysis_set.fna.gz

BAM=HG003.novaseq.pcr-free.35x.dedup.grch38_no_alt.chr20.bam
TRUTH=HG003_GRCh38_1_22_v4.2.1_benchmark.vcf.gz
BED=HG003_GRCh38_1_22_v4.2.1_benchmark_noinconsistent.bed

mkdir -p "${OUT}"
cd "${OUT}"

# Run htslib tools from the rocbio image so this needs nothing installed.
sam() { docker run --rm -v "${OUT}:${OUT}" -w "${OUT}" "${IMAGE}" bash -lc "$*"; }

get() { # url, dest
    if [[ -s "$2" ]]; then echo "  have $2"; return; fi
    echo "  fetching $2"
    curl -fSL --retry 3 --retry-delay 5 -o "$2.part" "$1"
    mv "$2.part" "$2"
}

echo "== reference (${REGION} only) =="
if [[ ! -s "${REGION}.fa" ]]; then
    get "${REF_URL}" GRCh38_no_alt.fna.gz
    # The BAM uses UCSC contig names, so the ucsc_ids analysis set is required.
    sam "samtools faidx GRCh38_no_alt.fna.gz 2>/dev/null || (zcat GRCh38_no_alt.fna.gz > GRCh38_no_alt.fa && samtools faidx GRCh38_no_alt.fa)"
    if [[ -s GRCh38_no_alt.fa ]]; then
        sam "samtools faidx GRCh38_no_alt.fa ${REGION} > ${REGION}.fa"
        rm -f GRCh38_no_alt.fa GRCh38_no_alt.fa.fai
    else
        sam "samtools faidx GRCh38_no_alt.fna.gz ${REGION} > ${REGION}.fa"
    fi
    rm -f GRCh38_no_alt.fna.gz GRCh38_no_alt.fna.gz.*
fi
sam "samtools faidx ${REGION}.fa"

echo "== reads =="
get "${DV}/${BAM}"     "${BAM}"
get "${DV}/${BAM}.bai" "${BAM}.bai"

if [[ ! -s HG003_R1.fastq.gz ]]; then
    echo "  BAM -> FASTQ (name-sorted, proper pairs only)"
    # -F 0x900 drops secondary/supplementary so each fragment appears once.
    sam "samtools view -u -F 0x900 ${BAM} ${REGION} \
         | samtools collate -u -O - /tmp/collate.\$\$ \
         | samtools fastq -1 HG003_R1.fastq.gz -2 HG003_R2.fastq.gz -0 /dev/null -s /dev/null -n -"
fi

echo "== truth (${REGION} subset) =="
get "${GIAB}/${TRUTH}"     "${TRUTH}"
get "${GIAB}/${TRUTH}.tbi" "${TRUTH}.tbi"
get "${GIAB}/${BED}"       "${BED}"

if [[ ! -s truth.vcf.gz ]]; then
    sam "bcftools view -r ${REGION} -Oz -o truth.vcf.gz ${TRUTH} && tabix -f -p vcf truth.vcf.gz"
fi
if [[ ! -s truth.bed ]]; then
    awk -v c="${REGION}" '$1==c' "${BED}" > truth.bed
fi

cat > samplesheet.csv <<CSV
sample,platform,fastq_1,fastq_2,bed
HG003,ilmn,${OUT}/HG003_R1.fastq.gz,${OUT}/HG003_R2.fastq.gz,
CSV

echo
echo "ready in ${OUT}:"
ls -lh "${REGION}.fa" HG003_R1.fastq.gz HG003_R2.fastq.gz truth.vcf.gz truth.bed 2>/dev/null | awk '{printf "  %-22s %s\n", $9, $5}'
echo
# Thresholds sit just under the measured baseline (SNP 0.99740, INDEL 0.99675)
# so a real regression trips them while run-to-run noise does not.
echo "run:  ./rocbio germline-sr --input ${OUT}/samplesheet.csv --fasta ${OUT}/${REGION}.fa \\"
echo "        --truth-vcf ${OUT}/truth.vcf.gz --truth-bed ${OUT}/truth.bed \\"
echo "        --outdir <dir> -- --min_snp_f1 0.996 --min_indel_f1 0.995"
