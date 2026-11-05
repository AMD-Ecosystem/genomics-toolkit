#!/usr/bin/env nextflow
/*
 * genomics-toolkit - GPU-accelerated genomics pipelines for AMD Instinct (ROCm)
 *
 *   nextflow run . -profile docker,local --pipeline germline_lr \
 *       --input samplesheet.csv --fasta GRCh38.fa --outdir results
 *
 * Or via the wrapper, which auto-detects GPU count and arch:
 *   ./genomics-toolkit germline-lr --input samplesheet.csv --fasta GRCh38.fa
 */

include { GERMLINE_LONGREAD  } from './workflows/germline_longread'
include { GERMLINE_SHORTREAD } from './workflows/germline_shortread'

workflow {
    main:
    if( GenomicsToolkit.flag(params.help) ) {
        log.info GenomicsToolkit.help(params, workflow.manifest.version)
    }
    else {
        def errs = GenomicsToolkit.problems(params)
        if( errs )
            error("genomics-toolkit: " + errs.join('\n       '))

        log.info "genomics-toolkit: target arch = ${params.gfx_arch ?: 'manifest default'}"
        log.info "genomics-toolkit: containers  = ${GenomicsToolkit.containerSummary(params)}"

        if( params.pipeline == 'germline_lr' )
            GERMLINE_LONGREAD()
        else
            GERMLINE_SHORTREAD()
    }

    // Bind everything the handler needs into locals: inside the closure neither
    // `workflow` nor `params` resolve to the run-level objects.
    def run      = workflow
    def outdir   = params.outdir
    def tracedir = params.tracedir
    run.onComplete {
        log.info """
        genomics-toolkit ${run.success ? 'SUCCESS' : 'FAILED'}
          duration : ${run.duration}
          outdir   : ${outdir}
          report   : ${tracedir}/report.html
        """.stripIndent()
    }
}
