/*
 * hap.py summary parsing and the F1 gate.
 *
 * hap.py writes a summary.csv with one row per (Type, Filter) pair; the PASS
 * rows for SNP and INDEL are the headline concordance numbers. Reading it here
 * rather than in a shell one-liner keeps the failure message specific about
 * which metric regressed and by how much.
 */
class Happy {

    /** PASS-row F1 per variant type, e.g. [SNP: 0.9987, INDEL: 0.9942]. */
    static Map parseSummary(Object csv) {
        def lines = new File(csv.toString()).readLines().findAll { it.trim() }
        if (lines.size() < 2) {
            throw new IllegalStateException("genomics-toolkit: hap.py summary is empty: ${csv}")
        }

        def header = splitCsv(lines[0])
        def iType   = header.indexOf('Type')
        def iFilter = header.indexOf('Filter')
        def iF1     = header.indexOf('METRIC.F1_Score')
        if (iType < 0 || iFilter < 0 || iF1 < 0) {
            throw new IllegalStateException(
                "genomics-toolkit: unexpected hap.py summary columns in ${csv}: ${header}")
        }

        def out = [:]
        lines.drop(1).each { line ->
            def f = splitCsv(line)
            if (f.size() > iF1 && f[iFilter] == 'PASS') {
                // hap.py leaves the cell empty when a type has no truth records
                out[f[iType]] = f[iF1] ? f[iF1].toDouble() : Double.NaN
            }
        }
        return out
    }

    /**
     * Returns a list of human-readable failures; empty means the gate passed.
     * A null threshold disables that check, and a missing or NaN metric is a
     * failure rather than a pass -- silently not measuring is the thing this
     * gate exists to prevent.
     */
    static List check(Map f1, Object minSnp, Object minIndel) {
        def problems = []
        [SNP: minSnp, INDEL: minIndel].each { type, min ->
            if (min == null) return
            def threshold = min as Double
            def got = f1[type]
            if (got == null || got.isNaN()) {
                problems << "${type}: no F1 in the hap.py summary (expected >= ${threshold})"
            }
            else if (got < threshold) {
                problems << "${type}: F1 ${sprintf('%.5f', got)} < required ${threshold}"
            }
        }
        return problems
    }

    static String describe(Map f1) {
        return f1.collect { type, v ->
            "${type}=${v == null || v.isNaN() ? 'n/a' : sprintf('%.5f', v)}"
        }.join(' ')
    }

    /** Minimal CSV field split; hap.py quotes nothing in the summary. */
    private static List splitCsv(String line) {
        return line.split(',', -1).collect { it.trim() }
    }
}
