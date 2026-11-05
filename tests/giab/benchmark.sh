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

# Run both lanes against GIAB and enforce the measured concordance.
#
# Thresholds sit just under the numbers this pipeline actually produced, so a
# real regression trips them while run-to-run noise does not. They are recorded
# here rather than in nextflow.config because they belong to these datasets, not
# to the pipeline.
#
#   measured 2026-11-03            SNP F1     INDEL F1   gate
#   short read  HG003 chr20 44x    0.99740    0.99675    0.996 / 0.995
#   long read   HG003 ONT demo     0.99876    0.83019    0.998 / 0.820
#
# The ONT model is pinned explicitly: the default targets R10.4.1+SUP and this
# demo is R9.4.1/Guppy 3.6.0 hac. A mismatch does not error, it just calls
# worse -- 0.28 INDEL F1 with the default, 0.76 with the right chemistry but the
# wrong basecaller.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
OUT="${BENCHMARK_OUTDIR:-${TMPDIR:-/tmp}/genomics-toolkit-benchmark}"

# Nextflow scratch is the bulk of a run -- tens of GB per lane -- and is pure
# intermediate state, so it goes by default. It is kept on failure regardless:
# deleting the work directory of a lane that just regressed throws away the only
# copy of what went wrong.
KEEP=0
declare -a LANE_ARGS=()
for arg in "$@"; do
    case "${arg}" in
        --keep) KEEP=1 ;;
        -h|--help)
            echo "usage: $0 [--keep] [ilmn|ont ...]"
            echo "  --keep   retain Nextflow work directories (default: removed when a lane passes)"
            exit 0 ;;
        *) LANE_ARGS+=("${arg}") ;;
    esac
done
LANES="${LANE_ARGS[*]:-ilmn ont}"

SR_SNP=${SR_SNP:-0.996}
SR_INDEL=${SR_INDEL:-0.995}
LR_SNP=${LR_SNP:-0.998}
LR_INDEL=${LR_INDEL:-0.820}
LR_MODEL=${LR_MODEL:-'r941_prom_hac_g360+g422'}

rc=0
declare -a SUMMARY

run_lane() {
    local platform="$1" data="${HERE}/data-$1" dir="${OUT}/$1"
    local cmd=() label

    # Always re-run the fetcher: downloads are skipped when present, but it
    # rewrites the samplesheet, whose absolute paths otherwise go stale the
    # moment the data directory is moved.
    echo "== preparing ${platform} benchmark data"
    "${HERE}/fetch.sh" "${platform}" >/dev/null

    rm -rf "${dir}"
    mkdir -p "${dir}"

    case "${platform}" in
        ilmn)
            label="short read"
            cmd=("${ROOT}/genomics-toolkit" germline-sr
                 --min-snp-f1 "${SR_SNP}" --min-indel-f1 "${SR_INDEL}")
            ;;
        ont)
            label="long read"
            cmd=("${ROOT}/genomics-toolkit" germline-lr
                 --min-snp-f1 "${LR_SNP}" --min-indel-f1 "${LR_INDEL}")
            ;;
        *) echo "benchmark: unknown lane '${platform}'" >&2; return 2 ;;
    esac

    cmd+=(--input "${data}/samplesheet.csv"
          --fasta "${data}/chr20.fa"
          --truth-vcf "${data}/truth.vcf.gz"
          --truth-bed "${data}/truth.bed"
          --outdir "${dir}" -w "${dir}/work")
    [[ "${platform}" == "ont" ]] && cmd+=(-- --clair3_model "${LR_MODEL}" -ansi-log false) \
                                 || cmd+=(-- -ansi-log false)

    echo "== ${label} (${platform})"
    if "${cmd[@]}" 2>&1 | tee "${dir}/run.log" | grep -E 'hap.py|accuracy gate'; then :; fi

    local line
    line=$(grep -oE '(INDEL|SNP)=[0-9.]+' "${dir}/run.log" | sort -u | tr '\n' ' ')
    if grep -q 'gate passed' "${dir}/run.log"; then
        SUMMARY+=("  PASS  ${label:-$platform}  ${line}")
        if [[ ${KEEP} -eq 0 && -d "${dir}/work" ]]; then
            local freed
            freed=$(du -sh "${dir}/work" 2>/dev/null | cut -f1)
            rm -rf "${dir}/work"
            echo "   cleaned ${freed} of scratch (--keep to retain)"
        fi
    else
        SUMMARY+=("  FAIL  ${label:-$platform}  ${line:-no hap.py summary}")
        echo "   work kept for debugging: ${dir}/work"
        rc=1
    fi
}

for lane in ${LANES}; do
    run_lane "${lane}"
done

echo
echo "benchmark summary"
printf '%s\n' "${SUMMARY[@]}"
echo
[[ ${rc} -eq 0 ]] && echo "all lanes within the measured baseline" \
                  || echo "at least one lane regressed; see ${OUT}/*/run.log" >&2
exit ${rc}
