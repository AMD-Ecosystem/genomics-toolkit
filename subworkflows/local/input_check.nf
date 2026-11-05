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
