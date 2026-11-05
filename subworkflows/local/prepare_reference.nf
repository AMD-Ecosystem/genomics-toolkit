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

include { SAMTOOLS_FAIDX  } from '../../modules/local/samtools/main'
include { MINIMAP2_INDEX  } from '../../modules/local/minimap2/index/main'

/*
 * Resolve (and build, if missing) every reference artefact a lane needs.
 * Prebuilt artefacts passed via params short-circuit the build processes, which
 * matters because indexing GRCh38 is tens of minutes.
 */
workflow PREPARE_REFERENCE {
    take:
    preset    // val: minimap2 preset; the index is preset-specific

    main:
    ch_versions = Channel.empty()

    if (!params.fasta)
        error "genomics-toolkit: --fasta is required"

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

    if (params.mm2_index) {
        ch_aligner_index = Channel.fromPath(params.mm2_index, checkIfExists: true).first()
    } else {
        MINIMAP2_INDEX(ch_fasta, preset)
        ch_aligner_index = MINIMAP2_INDEX.out.index
        ch_versions = ch_versions.mix(MINIMAP2_INDEX.out.versions)
    }

    emit:
    fasta         = ch_fasta
    fasta_fai     = ch_fasta_fai
    aligner_index = ch_aligner_index
    versions      = ch_versions
}
