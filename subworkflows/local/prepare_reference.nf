include { SAMTOOLS_FAIDX  } from '../../modules/local/samtools/main'
include { MINIMAP2_INDEX  } from '../../modules/local/minimap2/index/main'
include { MINIBWA_INDEX   } from '../../modules/local/minibwa/index/main'

/*
 * Resolve (and build, if missing) every reference artefact a lane needs.
 * Prebuilt artefacts passed via params short-circuit the build processes, which
 * matters because minimap2/minibwa indexing of GRCh38 is tens of minutes.
 */
workflow PREPARE_REFERENCE {
    take:
    aligner   // val: 'minimap2' | 'minibwa'
    preset    // val: minimap2 preset, ignored for minibwa

    main:
    ch_versions = Channel.empty()

    if (!params.fasta)
        error "rocbio: --fasta is required"

    ch_fasta = Channel.fromPath(params.fasta, checkIfExists: true).first()

    if (params.fasta_fai) {
        ch_fasta_fai = ch_fasta
            .combine(Channel.fromPath(params.fasta_fai, checkIfExists: true))
            .map { fa, fai -> [ fa, fai ] }
            .first()
    } else {
        SAMTOOLS_FAIDX(ch_fasta)
        ch_fasta_fai = SAMTOOLS_FAIDX.out.fasta_fai
        ch_versions  = ch_versions.mix(SAMTOOLS_FAIDX.out.versions)
    }

    ch_aligner_index = Channel.empty()

    if (aligner == 'minimap2') {
        if (params.mm2_index) {
            ch_aligner_index = Channel.fromPath(params.mm2_index, checkIfExists: true).first()
        } else {
            MINIMAP2_INDEX(ch_fasta, preset)
            ch_aligner_index = MINIMAP2_INDEX.out.index
            ch_versions = ch_versions.mix(MINIMAP2_INDEX.out.versions)
        }
    }
    else if (aligner == 'minibwa') {
        if (params.minibwa_index) {
            ch_aligner_index = ch_fasta
                .combine(Channel.fromPath("${params.minibwa_index}*", checkIfExists: true).collect().map{ [it] })
                .map { fa, idx -> [ fa, idx ] }
                .first()
        } else {
            MINIBWA_INDEX(ch_fasta)
            ch_aligner_index = MINIBWA_INDEX.out.index
            ch_versions = ch_versions.mix(MINIBWA_INDEX.out.versions)
        }
    }
    else {
        error "rocbio: unknown aligner '${aligner}'"
    }

    emit:
    fasta         = ch_fasta
    fasta_fai     = ch_fasta_fai
    aligner_index = ch_aligner_index
    versions      = ch_versions
}
