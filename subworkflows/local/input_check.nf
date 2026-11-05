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

/*
 * Samplesheet -> [ meta, [ reads ] ] and [ meta, bam ].
 *
 * Accepted columns (header required):
 *   sample    (required)  unique sample id
 *   platform  (optional)  ont | hifi | ilmn   - defaults to --platform
 *   fastq_1   (one of)    reads
 *   fastq_2   (optional)  mate file, paired-end short reads only
 *   bam       (one of)    pre-aligned BAM; enters downstream of alignment
 *   bed       (optional)  per-sample calling regions
 *
 * Row validation lives in lib/Samplesheet.groovy.
 */
workflow INPUT_CHECK {
    take:
    samplesheet      // path
    default_platform // val

    main:
    ch_rows = Channel
        .fromPath(samplesheet, checkIfExists: true)
        .splitCsv(header: true, strip: true)
        .map { row -> Samplesheet.parseRow(row, default_platform) }

    ch_rows
        .map { meta, files -> meta.id }
        .toList()
        .map { ids -> Samplesheet.checkUnique(ids) }
        .subscribe { n -> log.info "genomics-toolkit: ${n} sample(s) loaded from ${samplesheet}" }

    ch_split = ch_rows.branch { meta, files ->
        bam  : meta.input_type == 'bam'
        fastq: true
    }

    emit:
    reads = ch_split.fastq
    bams  = ch_split.bam.map { meta, files -> [ meta, files[0] ] }
}
