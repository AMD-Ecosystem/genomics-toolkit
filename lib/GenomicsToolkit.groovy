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

/** Pipeline registry + CLI-level validation, kept out of main.nf so the
 *  entrypoint script stays within Nextflow's strict script syntax. */
class GenomicsToolkit {

    static final Map<String, String> PIPELINES = [
        germline_lr: 'Long read (ONT/HiFi): minimap2-GPU -> Clair3-ROCm',
        germline_sr: 'Short read (Illumina): minimap2 -x sr -> DeepVariant-ROCm'
    ]

    static String names() { PIPELINES.keySet().join(' | ') }

    /**
     * Coerce a boolean-ish param.
     *
     * `--markdup false` on the command line arrives as the STRING "false",
     * which is truthy in Groovy - so a bare `if( params.markdup )` silently
     * does the opposite of what the user asked. Every boolean param must go
     * through here.
     */
    static boolean flag(value) {
        if( value == null ) return false
        if( value instanceof Boolean ) return value
        def s = value.toString().trim().toLowerCase()
        if( s in ['false', 'no', 'off', '0', ''] ) return false
        if( s in ['true', 'yes', 'on', '1'] ) return true
        throw new IllegalArgumentException("genomics-toolkit: cannot interpret '${value}' as true/false")
    }

    static String help(params, String version) {
        def rows = PIPELINES.collect { k, v -> "      ${k.padRight(14)} ${v}" }.join('\n')
        return """
    genomics-toolkit ${version}

    Usage:
      nextflow run . -profile <engine>,<executor> --pipeline <name> --input <csv> --fasta <ref.fa>

    Pipelines:
${rows}

    Required:
      --pipeline        one of ${names()}
      --input           samplesheet CSV (sample,platform,fastq_1[,fastq_2][,bed])
      --fasta           reference FASTA

    Common options:
      --outdir          output directory              [${params.outdir}]
      --platform        ont | hifi | ilmn             [${params.platform}]
      --gfx_arch        target arch, e.g. gfx950      [manifest default]
      --gpus_per_task   GPUs per GPU task             [${params.gpus_per_task}]
      --gpu_maxforks    concurrent GPU tasks          [${params.gpu_maxforks}]
      --gpu_binding     bind tasks to devices         [${params.gpu_binding}]
      --gpu_lock_dir    node-local device lock dir    [${params.gpu_lock_dir}]
      --markdup false   skip duplicate marking
      --truth_vcf/--truth_bed   run the hap.py accuracy gate

    Profiles:
      engines   docker | podman | singularity | apptainer | native
      executors local | slurm | k8s
      extras    test | gpu_ci | debug
    """.stripIndent()
    }

    /** Returns a list of human-readable problems; empty means valid. */
    static List<String> problems(params) {
        def errs = []
        if( !params.pipeline )
            errs << "--pipeline is required (one of: ${names()})"
        else if( !PIPELINES.containsKey(params.pipeline) )
            errs << "unknown --pipeline '${params.pipeline}'. Valid: ${names()}"
        if( !params.input )
            errs << "--input samplesheet is required"
        if( (params.gpu_maxforks as int) < 1 )
            errs << "--gpu_maxforks must be >= 1"
        if( (params.gpus_per_task as int) < 1 )
            errs << "--gpus_per_task must be >= 1"
        if( params.truth_vcf && !params.truth_bed )
            errs << "--truth_vcf requires --truth_bed"
        return errs
    }

    /** One-line summary of the resolved GPU component images, logged at startup so a
     *  wrong arch tag is obvious immediately instead of as a pull failure later. */
    static String containerSummary(params) {
        Components.summary(params)
    }
}
