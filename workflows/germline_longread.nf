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

include { ROCM_PREFLIGHT    } from '../modules/local/gpu/preflight/main'
include { CLAIR3_CALL       } from '../modules/local/clair3/call/main'
include { SAMTOOLS_STATS    } from '../modules/local/samtools/main'
include { COLLATE_VERSIONS  } from '../modules/local/utils/collate_versions/main'
include { INPUT_CHECK       } from '../subworkflows/local/input_check'
include { PREPARE_REFERENCE } from '../subworkflows/local/prepare_reference'
include { ALIGN_AND_PREP    } from '../subworkflows/local/align_and_prep'
include { BENCHMARK_VCF     } from '../subworkflows/local/benchmark_vcf'

/*
 * Long-read germline lane:  FASTQ -> minimap2-GPU -> BAM -> Clair3-ROCm -> VCF
 *
 * Clair3 has no GPU-accelerated counterpart elsewhere, so this is the lane where
 * ROCm can lead rather than catch up.
 */
workflow GERMLINE_LONGREAD {

    main:
    ch_versions = Channel.empty()

    if (!GenomicsToolkit.flag(params.skip_preflight)) {
        ROCM_PREFLIGHT(Channel.of('minimap2', 'clair3'))
        ch_versions = ch_versions.mix(ROCM_PREFLIGHT.out.versions)
    }

    INPUT_CHECK(params.input, params.platform)
    ch_versions = ch_versions.mix(Channel.empty())

    // Clair3's gVCF output is not wired up, so joint calling would silently
    // produce nothing here rather than a cohort VCF.
    if (GenomicsToolkit.flag(params.joint)) {
        log.warn "genomics-toolkit: --joint is short-read only for now; the long-read lane does not emit gVCFs"
    }

    // The ONT default targets R10.4.1/SUP. On older data Clair3 still runs and
    // still emits a VCF -- it just loses most of its INDEL accuracy -- so say
    // which model is in use rather than letting it pass silently.
    if (!params.clair3_model) {
        INPUT_CHECK.out.reads
            .map { meta, files -> meta.platform }
            .filter { it == 'ont' }
            .first()
            .subscribe { p ->
                log.warn "genomics-toolkit: Clair3 model '${Gpu.clair3Model(params, 'ont')}' " +
                         "(assumes R10.4.1 + SUP). The model name encodes chemistry AND " +
                         "basecaller, e.g. r941_prom_hac_g360+g422 is R9.4.1 + Guppy 3.6.0 hac. " +
                         "Mismatched data still calls, just worse -- set --clair3_model to match."
            }
    }

    def preset = Gpu.mm2Preset(params.platform)

    PREPARE_REFERENCE(preset)
    ch_versions = ch_versions.mix(PREPARE_REFERENCE.out.versions)

    // long reads start at effectively random positions, so position-based
    // duplicate marking only destroys real coverage
    ALIGN_AND_PREP(
        INPUT_CHECK.out.reads,
        INPUT_CHECK.out.bams,
        PREPARE_REFERENCE.out.aligner_index,
        preset,
        false
    )
    ch_versions = ch_versions.mix(ALIGN_AND_PREP.out.versions)

    if (!GenomicsToolkit.flag(params.skip_qc)) {
        SAMTOOLS_STATS(ALIGN_AND_PREP.out.bam_bai, PREPARE_REFERENCE.out.fasta_fai)
        ch_versions = ch_versions.mix(SAMTOOLS_STATS.out.versions)
    }

    CLAIR3_CALL(ALIGN_AND_PREP.out.bam_bai, PREPARE_REFERENCE.out.fasta_fai)
    ch_versions = ch_versions.mix(CLAIR3_CALL.out.versions)

    ch_vcf_tbi = CLAIR3_CALL.out.vcf.join(CLAIR3_CALL.out.tbi).map { meta, vcf, tbi -> [ meta, vcf, tbi ] }

    BENCHMARK_VCF(ch_vcf_tbi, PREPARE_REFERENCE.out.fasta_fai)
    ch_versions = ch_versions.mix(BENCHMARK_VCF.out.versions)

    COLLATE_VERSIONS(ch_versions.unique().collectFile(name: 'collated_versions.yml'))

    emit:
    vcf      = ch_vcf_tbi
    bam      = ALIGN_AND_PREP.out.bam_bai
    versions = COLLATE_VERSIONS.out.yml
}
