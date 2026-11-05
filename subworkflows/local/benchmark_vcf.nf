// MIT License
//
// Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

include { HAPPY_BENCHMARK } from '../../modules/local/happy/benchmark/main'

/*
 * Optional accuracy gate: compare called VCFs against a truth set (GIAB etc.)
 * and assert a minimum F1. Enabled by passing --truth_vcf/--truth_bed.
 */
workflow BENCHMARK_VCF {
    take:
    vcf_tbi    // [ meta, vcf, tbi ]
    fasta_fai  // [ fasta, fai ]

    main:
    ch_versions = Channel.empty()
    ch_summary  = Channel.empty()

    if (params.truth_vcf && params.truth_bed) {
        ch_truth = Channel
            .fromPath(params.truth_vcf, checkIfExists: true)
            .map { v ->
                def tbi = file("${v}.tbi")
                if (!tbi.exists()) error "genomics-toolkit: truth VCF index not found: ${tbi}"
                [ v, tbi, file(params.truth_bed, checkIfExists: true) ]
            }
            .first()

        HAPPY_BENCHMARK(vcf_tbi, ch_truth, fasta_fai)
        ch_summary  = HAPPY_BENCHMARK.out.summary
        ch_versions = ch_versions.mix(HAPPY_BENCHMARK.out.versions)

        def minSnp   = params.min_snp_f1
        def minIndel = params.min_indel_f1

        ch_summary.subscribe { meta, csv ->
            def f1 = Happy.parseSummary(csv)
            def problems = Happy.check(f1, minSnp, minIndel)
            if (problems) {
                // the gate is the point: a regression must stop the run, not
                // leave a passing exit code with a bad number in the log
                error "genomics-toolkit: accuracy gate failed for ${meta.id} (${Happy.describe(f1)})\n" +
                      problems.collect { "  - ${it}" }.join('\n')
            }
            log.info "genomics-toolkit: hap.py ${meta.id} ${Happy.describe(f1)}" +
                     (minSnp == null && minIndel == null ? ' (no threshold set)' : ' [gate passed]')
        }
    }

    emit:
    summary  = ch_summary
    versions = ch_versions
}
