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

include { MINIMAP2_ALIGN   } from '../../modules/local/minimap2/align/main'
include { SAMTOOLS_SORT    } from '../../modules/local/samtools/main'
include { SAMTOOLS_SORT as SAMTOOLS_SORT_INPUT } from '../../modules/local/samtools/main'
include { SAMTOOLS_MARKDUP } from '../../modules/local/samtools/main'
include { SAMTOOLS_INDEX   } from '../../modules/local/samtools/main'

/*
 * FASTQ -> analysis-ready, indexed BAM.
 *
 * This is the alignment-to-BAM stage. Today only the alignment step is on the GPU;
 * sort/markdup remain CPU (samtools). The stage boundary is explicit so a future
 * GPU HIP implementation drops in by swapping two include statements.
 *
 * minimap2 serves both lanes: `-x sr` for Illumina, `map-ont`/`map-hifi` for
 * long reads.
 *
 * Pre-aligned BAMs join after alignment and skip duplicate marking: `bam` in the
 * samplesheet means analysis-ready. They are still sorted, because nothing
 * guarantees an arbitrary input BAM is in coordinate order and indexing would
 * then fail.
 */
workflow ALIGN_AND_PREP {
    take:
    reads          // [ meta, [ fastq ] ]
    bams           // [ meta, bam ]  pre-aligned input
    aligner_index  // path(mmi)
    preset         // val: map-ont | map-hifi | sr
    want_markdup   // val: duplicate marking is a short-read concept

    main:
    ch_versions = Channel.empty()

    MINIMAP2_ALIGN(reads, aligner_index, preset)
    ch_raw_bam  = MINIMAP2_ALIGN.out.bam
    ch_versions = ch_versions.mix(MINIMAP2_ALIGN.out.versions)

    ch_markdup_metrics = Channel.empty()

    if (want_markdup && GenomicsToolkit.flag(params.markdup)) {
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

    SAMTOOLS_SORT_INPUT(bams, false)
    ch_versions = ch_versions.mix(SAMTOOLS_SORT_INPUT.out.versions)

    SAMTOOLS_INDEX(ch_bam.mix(SAMTOOLS_SORT_INPUT.out.bam))
    ch_versions = ch_versions.mix(SAMTOOLS_INDEX.out.versions)

    emit:
    bam_bai         = SAMTOOLS_INDEX.out.bam_bai   // [ meta, bam, bai ]
    markdup_metrics = ch_markdup_metrics
    versions        = ch_versions
}
