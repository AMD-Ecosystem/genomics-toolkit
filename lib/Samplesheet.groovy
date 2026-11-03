import nextflow.Nextflow

/**
 * Samplesheet row -> [ meta, [ reads ] ].
 *
 * Validation is eager and total: a bad path or an impossible platform/layout
 * combination fails before a single task is submitted, not three hours into a
 * run. Lives in lib/ because Nextflow's strict script syntax forbids top-level
 * declarations in .nf files.
 */
class Samplesheet {

    static final List<String> PLATFORMS = ['ont', 'hifi', 'ilmn']
    static final List<String> COLUMNS   = ['sample', 'platform', 'fastq_1', 'fastq_2', 'bam', 'bed']

    static List parseRow(Map row, String defaultPlatform) {
        def sample = row.sample?.toString()?.trim()
        if( !sample )
            throw new IllegalArgumentException("samplesheet row is missing a 'sample' value: ${row}")

        def platform = (row.platform?.toString()?.trim() ?: defaultPlatform)?.toLowerCase()
        if( !(platform in PLATFORMS) )
            throw new IllegalArgumentException("sample '${sample}': platform '${platform}' is not one of ${PLATFORMS}")

        def bedraw = row.bed?.toString()?.trim()
        def bed    = bedraw ? Nextflow.file(bedraw, checkIfExists: true) : null

        def r1raw  = row.fastq_1?.toString()?.trim()
        def bamraw = row.bam?.toString()?.trim()

        if( r1raw && bamraw )
            throw new IllegalArgumentException("sample '${sample}': give either 'fastq_1' or 'bam', not both")
        if( !r1raw && !bamraw )
            throw new IllegalArgumentException("sample '${sample}': one of 'fastq_1' or 'bam' is required")

        // A pre-aligned BAM enters downstream of alignment, so no reads and no
        // aligner preset apply to it.
        if( bamraw ) {
            if( row.fastq_2?.toString()?.trim() )
                throw new IllegalArgumentException("sample '${sample}': 'fastq_2' is meaningless alongside 'bam'")
            def meta = [
                id        : sample,
                platform  : platform,
                single_end: true,
                input_type: 'bam',
                bed       : bed
            ]
            return [ meta, [ Nextflow.file(bamraw, checkIfExists: true) ] ]
        }

        def r1 = Nextflow.file(r1raw, checkIfExists: true)
        def r2raw = row.fastq_2?.toString()?.trim()
        def r2 = r2raw ? Nextflow.file(r2raw, checkIfExists: true) : null

        if( r2 && platform != 'ilmn' )
            throw new IllegalArgumentException("sample '${sample}': paired 'fastq_2' is only valid for platform 'ilmn'")

        def meta = [
            id        : sample,
            platform  : platform,
            single_end: (r2 == null),
            input_type: 'fastq',
            bed       : bed
        ]
        return [ meta, r2 ? [ r1, r2 ] : [ r1 ] ]
    }

    /** Throws on duplicate sample ids, which would otherwise silently clobber outputs. */
    static int checkUnique(List<String> ids) {
        def dups = ids.countBy { it }.findAll { k, v -> v > 1 }.keySet()
        if( dups )
            throw new IllegalArgumentException("duplicate sample id(s) in samplesheet: ${dups.join(', ')}")
        return ids.size()
    }
}
