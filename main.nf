#!/usr/bin/env nextflow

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
