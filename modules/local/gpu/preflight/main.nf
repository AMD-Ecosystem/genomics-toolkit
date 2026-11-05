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
 * Validate the GPU sandbox of ONE component image before any real work starts.
 *
 * Runs per GPU component rather than once globally: each component ships its
 * own image from its own repo, so "a GPU is visible" has to be true in each of
 * them. An arch-mismatched or CPU-only image is then caught in seconds instead
 * of after the aligner has already run.
 */
process ROCM_PREFLIGHT {
    tag { component }
    label 'process_single'
    label 'gpu'

    // Always re-run: the answer depends on the node we land on, not on inputs.
    cache false

    container { Components.image(component, params) }

    input:
    val component

    output:
    path "rocm_preflight.${component}.json", emit: report
    path 'versions.yml'                    , emit: versions

    script:
    def strict = GenomicsToolkit.flag(params.rocm_strict) ? '--strict' : ''
    def expect = params.gfx_arch ? "--expect ${params.gfx_arch}" : ''
    def bind   = Gpu.bind(task, params)
    """
    ${bind} gpu-preflight ${strict} ${expect} --out rocm_preflight.${component}.json

    cat <<-END_VERSIONS > versions.yml
    "${task.process} (${component})":
        image: ${Components.image(component, params)}
        rocm: \$(sed -n 's/.*"rocm_version": "\\([^"]*\\)".*/\\1/p' rocm_preflight.${component}.json)
        gpus: \$(sed -n 's/.*"gpu_count": \\([0-9]*\\).*/\\1/p' rocm_preflight.${component}.json)
        archs: \$(sed -n 's/.*"archs": \\[\\(.*\\)\\].*/\\1/p' rocm_preflight.${component}.json | tr -d '"')
    END_VERSIONS
    """

    stub:
    """
    echo '{"ok":true,"gpu_count":0,"archs":[],"problems":["stub"]}' > rocm_preflight.${component}.json
    echo '"${task.process} (${component})": {rocm: stub}' > versions.yml
    """
}
