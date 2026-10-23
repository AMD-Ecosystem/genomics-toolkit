process ROCM_PREFLIGHT {
    tag 'rocm'
    label 'process_single'
    label 'gpu'

    // Always re-run: the answer depends on the node we land on, not on inputs.
    cache false

    container { Containers.image('base', params) }

    output:
    path 'rocm_preflight.json', emit: report
    path 'versions.yml'       , emit: versions

    script:
    def strict = params.rocm_strict ? '--strict' : ''
    def expect = params.gfx_arch ? "--expect ${params.gfx_arch}" : ''
    def bind   = Rocm.bind(task, params)
    """
    ${bind} rocm-preflight ${strict} ${expect} --out rocm_preflight.json

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        rocm: \$(cat /opt/rocm/.info/version 2>/dev/null || echo "unknown")
        gpus: \$(python3 -c "import json;print(json.load(open('rocm_preflight.json'))['gpu_count'])")
        arch: \$(python3 -c "import json;print(','.join(json.load(open('rocm_preflight.json'))['archs']) or 'none')")
    END_VERSIONS
    """

    stub:
    """
    echo '{"ok":true,"gpu_count":0,"archs":[],"problems":["stub"]}' > rocm_preflight.json
    echo '"${task.process}": {rocm: stub}' > versions.yml
    """
}
