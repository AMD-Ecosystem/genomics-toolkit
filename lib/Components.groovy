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

import groovy.json.JsonSlurper

/**
 * genomics-toolkit ships as one self-contained image with every component installed, so
 * every process resolves to the SAME image reference. The per-component name is
 * kept in the module signatures because it still drives:
 *
 *   - per-component overrides (--component_image_clair3 <dev build>)
 *   - the preflight tag, so a failure names the component that failed
 *   - `genomics-toolkit components info <name>` for standalone use
 *
 * Under `-profile native` (the normal case when you are already INSIDE the
 * image) the container directive is ignored and everything resolves on PATH.
 */
class Components {

    private static Map cache = null

    static synchronized Map registry(params) {
        if( cache == null ) {
            def f = new File(params.component_registry.toString())
            if( !f.exists() )
                throw new IllegalStateException("genomics-toolkit: component registry not found at ${f}")
            cache = new JsonSlurper().parse(f) as Map
        }
        return cache
    }

    static Map spec(String name, params) {
        def c = registry(params).components[name]
        if( c == null )
            throw new IllegalArgumentException(
                "genomics-toolkit: unknown component '${name}'. Installed: ${names(params).join(', ')}")
        return c as Map
    }

    static String arch(params) {
        params.gfx_arch ?: registry(params).gfx_arch_default
    }

    static String rocmVersion(params) {
        (params.containsKey('rocm_version') && params.rocm_version)
            ? params.rocm_version.toString()
            : registry(params).rocm_default.toString()
    }

    /** The single self-contained genomics-toolkit image.
     *
     *  Not arch-tagged: one image covers every supported gfx target
     *  (GFX_ARCH="gfx942;gfx950"). The tag carries the ROCm version because the
     *  build is parameterised by it; 10.0 is the version we validate against.
     */
    static String unified(params) {
        def img = registry(params).image
        def ref = "${img.name}:${img.version}-rocm${rocmVersion(params)}"

        def mirror = params.containsKey('image_registry') ? params.image_registry : null
        if( mirror ) {
            def path = ref.toString()
            def head = path.tokenize('/')[0]
            if( head.contains('.') || head.contains(':') )
                path = path.substring(head.length() + 1)
            ref = "${mirror}/${path}"
        }
        return ref.toString()
    }

    static String image(String name, params) {
        def c = spec(name, params)
        def key = "component_image_${name}".toString()
        if( params.containsKey(key) && params[key] )
            return params[key].toString()
        // hap.py stays out of the genomics-toolkit image: the accuracy gate must not run
        // on vendor-assembled tooling to be credible
        def prebuilt = c.source?.prebuilt_image
        if( prebuilt )
            return prebuilt.toString()
        return unified(params)
    }

    static List<String> names(params) {
        new ArrayList<String>(registry(params).components.keySet())
    }

    static List<String> gpuComponents(params) {
        registry(params).components.findAll { k, v -> v.gpu }*.key
    }

    static String summary(params) {
        "${unified(params)} [${names(params).join(' ')}]"
    }
}
