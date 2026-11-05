process MINIMAP2_ALIGN {
    tag { meta.id }
    label 'process_high'
    label 'gpu'

    container { Components.image('minimap2', params) }

    input:
    tuple val(meta), path(reads)
    path  index          // .mmi or .fa
    val   preset

    output:
    tuple val(meta), path("*.bam"), emit: bam
    path 'versions.yml'           , emit: versions

    script:
    def args    = task.ext.args   ?: ''
    def prefix  = task.ext.prefix ?: "${meta.id}"
    def bind    = Gpu.bind(task, params)
    def use_gpu = GenomicsToolkit.flag(params.gpu_align) ? 'true' : 'false'
    // minimap2 threads are the bottleneck on the CPU side of the pipe; leave
    // a couple of cores for the BAM encoder downstream
    def mm_cpus = Math.max(1, (task.cpus as int) - 2)
    """
    GPU_ARGS=""
    if [ "${use_gpu}" = "true" ]; then
        GPU_ARGS="--gpu-chain --gpu-align"
        if [ -f "${params.mm2_gpu_cfg}" ]; then
            GPU_ARGS="\$GPU_ARGS --gpu-cfg ${params.mm2_gpu_cfg}"
        else
            echo "[warn] minimap2 GPU config not found at ${params.mm2_gpu_cfg}; using built-in defaults" >&2
        fi
    fi

    ${bind} minimap2 \\
        -ax ${preset} \\
        \$GPU_ARGS \\
        -t ${mm_cpus} \\
        ${args} \\
        ${index} \\
        ${reads} \\
      | samtools view -@ 2 -b -o ${prefix}.bam -

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        minimap2: \$(minimap2 --version 2>&1)
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
        gpu: ${use_gpu}
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    "touch ${prefix}.bam; echo '\"${task.process}\": {minimap2: stub}' > versions.yml"
}
