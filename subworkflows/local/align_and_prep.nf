include { MINIMAP2_ALIGN   } from '../../modules/local/minimap2/align/main'
include { MINIBWA_MAP      } from '../../modules/local/minibwa/map/main'
include { SAMTOOLS_SORT    } from '../../modules/local/samtools/main'
include { SAMTOOLS_MARKDUP } from '../../modules/local/samtools/main'
include { SAMTOOLS_INDEX   } from '../../modules/local/samtools/main'

/*
 * FASTQ -> analysis-ready, indexed BAM.
 *
 * This is the `fq2bam` equivalent. Today only the alignment step is on the GPU;
 * sort/markdup remain CPU (samtools). The stage boundary is explicit so a future
 * `rocbam` HIP implementation drops in by swapping two include statements.
 */
workflow ALIGN_AND_PREP {
    take:
    reads          // [ meta, [ fastq ] ]
    aligner        // val
    aligner_index  // minimap2: path(mmi) | minibwa: [ fasta, index_files ]
    preset         // val

    main:
    ch_versions = Channel.empty()

    if (aligner == 'minimap2') {
        MINIMAP2_ALIGN(reads, aligner_index, preset)
        ch_raw_bam  = MINIMAP2_ALIGN.out.bam
        ch_versions = ch_versions.mix(MINIMAP2_ALIGN.out.versions)
    }
    else {
        MINIBWA_MAP(reads, aligner_index)
        ch_raw_bam  = MINIBWA_MAP.out.bam
        ch_versions = ch_versions.mix(MINIBWA_MAP.out.versions)
    }

    ch_markdup_metrics = Channel.empty()

    // Duplicate marking is a short-read concept: ONT/HiFi reads start at
    // effectively random positions, so position-based dedup only destroys
    // real coverage. Default it off for long-read aligners.
    def do_markdup = Rocbio.flag(params.markdup) && aligner != 'minimap2'

    if (do_markdup) {
        // markdup does its own collate/fixmate/sort, so skip the standalone sort
        SAMTOOLS_MARKDUP(ch_raw_bam)
        ch_bam             = SAMTOOLS_MARKDUP.out.bam
        ch_markdup_metrics = SAMTOOLS_MARKDUP.out.metrics
        ch_versions        = ch_versions.mix(SAMTOOLS_MARKDUP.out.versions)
    } else {
        SAMTOOLS_SORT(ch_raw_bam, false)
        ch_bam      = SAMTOOLS_SORT.out.bam
        ch_versions = ch_versions.mix(SAMTOOLS_SORT.out.versions)
    }

    SAMTOOLS_INDEX(ch_bam)
    ch_versions = ch_versions.mix(SAMTOOLS_INDEX.out.versions)

    emit:
    bam_bai         = SAMTOOLS_INDEX.out.bam_bai   // [ meta, bam, bai ]
    markdup_metrics = ch_markdup_metrics
    versions        = ch_versions
}
