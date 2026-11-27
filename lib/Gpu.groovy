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

/**
 * Helpers for emitting the gpu-exec device-binding prefix into task scripts.
 *
 * Returns an empty string when binding is disabled or when the executor already
 * fences devices for us (K8s device plugin, SLURM --gres), so the same module
 * source works unchanged in every deployment.
 */
class Gpu {

    static final Set<String> FENCED_EXECUTORS = ['k8s', 'awsbatch', 'google-batch'] as Set

    static String bind(task, params, int slots = 0) {
        if (!GenomicsToolkit.flag(params.gpu_binding)) return ''
        if (task?.executor in FENCED_EXECUTORS) return ''
        def n = slots > 0 ? slots : (params.gpus_per_task as int)
        return "gpu-exec --slots ${n} --lock-dir '${params.gpu_lock_dir}' --var ${params.gpu_binding_var} --"
    }

    /** Launch prefix for a caller with no CPU flag of its own: TensorFlow takes any device it can see. */
    static String bindOrHide(task, params) {
        return GenomicsToolkit.flag(params.gpu_call) ? bind(task, params) : 'HIP_VISIBLE_DEVICES=-1'
    }

    /** Clair3 pretrained model name for a sequencing platform. */
    static String clair3Model(params, String platform) {
        if (params.clair3_model) return params.clair3_model
        switch (platform?.toLowerCase()) {
            case 'ont' : return 'r1041_e82_400bps_sup_v520'
            case 'hifi': return 'hifi_revio'
            case 'ilmn': return 'ilmn'
            default    : throw new IllegalArgumentException("genomics-toolkit: no default Clair3 model for platform '${platform}'")
        }
    }

    /** DeepVariant --model_type for a sequencing platform. */
    static String dvModelType(params, String platform) {
        if (params.dv_model_type) return params.dv_model_type
        switch (platform?.toLowerCase()) {
            case 'ilmn': return 'WGS'
            case 'wes' : return 'WES'
            case 'hifi': return 'PACBIO'
            case 'ont' : return 'ONT_R104'
            default    : throw new IllegalArgumentException("genomics-toolkit: no default DeepVariant model for platform '${platform}'")
        }
    }

    /** minimap2 preset for a sequencing platform. */
    static String mm2Preset(String platform) {
        switch (platform?.toLowerCase()) {
            case 'ont' : return 'map-ont'
            case 'hifi': return 'map-hifi'
            case 'ilmn': return 'sr'
            default    : throw new IllegalArgumentException("genomics-toolkit: no minimap2 preset for platform '${platform}'")
        }
    }
}
