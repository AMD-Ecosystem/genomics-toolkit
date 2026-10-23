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
                if (!tbi.exists()) error "rocbio: truth VCF index not found: ${tbi}"
                [ v, tbi, file(params.truth_bed, checkIfExists: true) ]
            }
            .first()

        HAPPY_BENCHMARK(vcf_tbi, ch_truth, fasta_fai)
        ch_summary  = HAPPY_BENCHMARK.out.summary
        ch_versions = ch_versions.mix(HAPPY_BENCHMARK.out.versions)

        ch_summary.subscribe { meta, csv ->
            log.info "rocbio: hap.py summary for ${meta.id} -> ${csv}"
        }
    }

    emit:
    summary  = ch_summary
    versions = ch_versions
}
