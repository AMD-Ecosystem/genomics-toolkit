include { ROCM_PREFLIGHT    } from '../modules/local/rocm/preflight/main'
include { DEEPVARIANT_CALL  } from '../modules/local/deepvariant/call/main'
include { SAMTOOLS_STATS    } from '../modules/local/samtools/main'
include { COLLATE_VERSIONS  } from '../modules/local/utils/collate_versions/main'
include { INPUT_CHECK       } from '../subworkflows/local/input_check'
include { PREPARE_REFERENCE } from '../subworkflows/local/prepare_reference'
include { ALIGN_AND_PREP    } from '../subworkflows/local/align_and_prep'
include { BENCHMARK_VCF     } from '../subworkflows/local/benchmark_vcf'
include { JOINT_GENOTYPE    } from '../subworkflows/local/joint_genotype'

/*
 * Short-read germline lane: FASTQ -> minimap2 (-x sr) -> sort/markdup -> DeepVariant-ROCm
 *
 * Direct Parabricks `fq2bam + deepvariant` analogue. The sort/markdup/BQSR block
 * is CPU today - see docs/architecture.md, "the rocbam gap".
 */
workflow GERMLINE_SHORTREAD {

    main:
    ch_versions = Channel.empty()

    if (!Rocbio.flag(params.skip_preflight)) {
        ROCM_PREFLIGHT(Channel.of('minimap2', 'deepvariant'))
        ch_versions = ch_versions.mix(ROCM_PREFLIGHT.out.versions)
    }

    INPUT_CHECK(params.input, 'ilmn')

    // minimap2 covers short reads too, via the `sr` preset
    def preset = Rocm.mm2Preset('ilmn')

    PREPARE_REFERENCE(preset)
    ch_versions = ch_versions.mix(PREPARE_REFERENCE.out.versions)

    ALIGN_AND_PREP(
        INPUT_CHECK.out.reads,
        INPUT_CHECK.out.bams,
        PREPARE_REFERENCE.out.aligner_index,
        preset,
        true
    )
    ch_versions = ch_versions.mix(ALIGN_AND_PREP.out.versions)

    if (!Rocbio.flag(params.skip_qc)) {
        SAMTOOLS_STATS(ALIGN_AND_PREP.out.bam_bai, PREPARE_REFERENCE.out.fasta_fai)
        ch_versions = ch_versions.mix(SAMTOOLS_STATS.out.versions)
    }

    DEEPVARIANT_CALL(ALIGN_AND_PREP.out.bam_bai, PREPARE_REFERENCE.out.fasta_fai)
    ch_versions = ch_versions.mix(DEEPVARIANT_CALL.out.versions)

    ch_vcf_tbi = DEEPVARIANT_CALL.out.vcf.join(DEEPVARIANT_CALL.out.tbi).map { meta, vcf, tbi -> [ meta, vcf, tbi ] }

    BENCHMARK_VCF(ch_vcf_tbi, PREPARE_REFERENCE.out.fasta_fai)
    ch_versions = ch_versions.mix(BENCHMARK_VCF.out.versions)

    ch_joint = Channel.empty()
    if (Rocbio.flag(params.joint)) {
        JOINT_GENOTYPE(DEEPVARIANT_CALL.out.gvcf, params.cohort_id)
        ch_joint    = JOINT_GENOTYPE.out.vcf
        ch_versions = ch_versions.mix(JOINT_GENOTYPE.out.versions)
    }

    COLLATE_VERSIONS(ch_versions.unique().collectFile(name: 'collated_versions.yml'))

    emit:
    vcf      = ch_vcf_tbi
    joint    = ch_joint
    bam      = ALIGN_AND_PREP.out.bam_bai
    versions = COLLATE_VERSIONS.out.yml
}
