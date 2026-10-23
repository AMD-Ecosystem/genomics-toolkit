/*
 * Samplesheet -> [ meta, [ reads ] ].
 *
 * Accepted columns (header required):
 *   sample    (required)  unique sample id
 *   platform  (optional)  ont | hifi | ilmn   - defaults to --platform
 *   fastq_1   (required)  reads
 *   fastq_2   (optional)  mate file, paired-end short reads only
 *   bed       (optional)  per-sample calling regions
 *
 * Row validation lives in lib/Samplesheet.groovy.
 */
workflow INPUT_CHECK {
    take:
    samplesheet      // path
    default_platform // val

    main:
    ch_reads = Channel
        .fromPath(samplesheet, checkIfExists: true)
        .splitCsv(header: true, strip: true)
        .map { row -> Samplesheet.parseRow(row, default_platform) }

    ch_reads
        .map { meta, reads -> meta.id }
        .toList()
        .map { ids -> Samplesheet.checkUnique(ids) }
        .subscribe { n -> log.info "rocbio: ${n} sample(s) loaded from ${samplesheet}" }

    emit:
    reads = ch_reads
}
