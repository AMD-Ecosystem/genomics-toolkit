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
