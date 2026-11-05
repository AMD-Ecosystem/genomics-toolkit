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

include { GLNEXUS_JOINT } from '../../modules/local/glnexus/main'
include { BCFTOOLS_VIEW } from '../../modules/local/bcftools/main'

/*
 * Per-sample gVCFs -> one cohort VCF.
 *
 * Joint genotyping needs every sample, so this is a gather point: the pipeline
 * is otherwise per-sample and fully parallel. Fewer than two samples is not an
 * error -- a one-sample cohort is just the sample -- so it is skipped with a
 * note rather than failing a run that happened to have one input.
 */
workflow JOINT_GENOTYPE {
    take:
    gvcfs    // [ meta, gvcf ]
    cohort   // val: cohort name

    main:
    ch_versions = Channel.empty()
    ch_vcf      = Channel.empty()

    ch_collected = gvcfs
        .map { meta, gvcf -> gvcf }
        .collect()
        .map { files -> [ [ id: cohort, n: files.size() ], files ] }
        .filter { meta, files ->
            if (meta.n < 2) {
                log.info "genomics-toolkit: joint genotyping skipped, needs 2+ samples (got ${meta.n})"
                return false
            }
            true
        }

    GLNEXUS_JOINT(ch_collected)
    ch_versions = ch_versions.mix(GLNEXUS_JOINT.out.versions)

    BCFTOOLS_VIEW(GLNEXUS_JOINT.out.bcf)
    ch_vcf      = BCFTOOLS_VIEW.out.vcf_tbi
    ch_versions = ch_versions.mix(BCFTOOLS_VIEW.out.versions)

    emit:
    vcf      = ch_vcf
    versions = ch_versions
}
