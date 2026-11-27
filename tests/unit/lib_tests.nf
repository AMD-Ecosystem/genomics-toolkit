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
 * Unit tests for the Groovy helpers in lib/.
 *
 * Runs under Nextflow rather than plain Groovy because Samplesheet calls
 * Nextflow.file(), which needs the runtime:
 *     nextflow run tests/unit/lib_tests.nf -lib lib
 *
 * Cases are a name -> closure map invoked with .call(): the strict parser will
 * not accept calling a local closure as a bare function. Totals print on the
 * "unit-results:" line so CI can report counts rather than a bare exit code.
 */

workflow {

    def tmp = java.nio.file.Files.createTempDirectory('gt-unit').toFile()

    def writeCsv = { String body ->
        def f = new File(tmp, "s${System.nanoTime()}.csv")
        f.text = body
        f.absolutePath
    }

    def touch = { String name ->
        def f = new File(tmp, name)
        f.text = ''
        f.absolutePath
    }

    def throwsOf = { Class type, Closure body ->
        try {
            body.call()
        }
        catch (Throwable t) {
            if (!type.isInstance(t))
                throw new AssertionError("expected ${type.simpleName}, got ${t.class.simpleName}: ${t.message}" as Object)
            return true
        }
        throw new AssertionError("expected ${type.simpleName}, nothing thrown" as Object)
    }

    // Components reads the real registry.json, so these cases test the shipped
    // registry rather than a fixture -- that is the point, the file is the
    // thing that decides which image each component runs in.
    // projectDir is this script's directory, so climb back to the repo root.
    def registryParams = { ->
        def reg = java.nio.file.Paths.get("${projectDir}/../../components/registry.json").normalize()
        assert reg.toFile().exists() : "registry not found at ${reg}"
        [component_registry: reg.toString()]
    }

    def HEADER = 'Type,Filter,METRIC.F1_Score'

    def cases = [

    'parseSummary reads PASS rows only': {
        def f1 = Happy.parseSummary(writeCsv.call("${HEADER}\nSNP,PASS,0.99740\nSNP,ALL,0.90000\nINDEL,PASS,0.99675\n"))
        assert f1.SNP == 0.99740d
        assert f1.INDEL == 0.99675d
        assert f1.size() == 2
    },

    'parseSummary maps an empty F1 cell to NaN, not to a pass': {
        def f1 = Happy.parseSummary(writeCsv.call("${HEADER}\nSNP,PASS,0.99740\nINDEL,PASS,\n"))
        assert f1.INDEL.isNaN()
    },

    'parseSummary rejects an empty summary': {
        throwsOf.call(IllegalStateException, { Happy.parseSummary(writeCsv.call("${HEADER}\n")) })
    },

    'parseSummary rejects unexpected columns': {
        throwsOf.call(IllegalStateException, { Happy.parseSummary(writeCsv.call("Type,Filter,OTHER\nSNP,PASS,1.0\n")) })
    },

    'parseSummary tolerates column reordering': {
        assert Happy.parseSummary(writeCsv.call("METRIC.F1_Score,Filter,Type\n0.5,PASS,SNP\n")).SNP == 0.5d
    },

    'check passes when both metrics clear their thresholds': {
        assert Happy.check([SNP: 0.9974d, INDEL: 0.9967d], 0.996d, 0.995d) == []
    },

    'check fails a metric below threshold': {
        def p = Happy.check([SNP: 0.99d, INDEL: 0.9967d], 0.996d, 0.995d)
        assert p.size() == 1
        assert p[0].startsWith('SNP:')
    },

    'check fails closed on a missing metric': {
        def p = Happy.check([SNP: 0.9974d], 0.996d, 0.995d)
        assert p.size() == 1
        assert p[0].contains('no F1')
    },

    'check fails closed on NaN': {
        def p = Happy.check([SNP: 0.9974d, INDEL: Double.NaN], 0.996d, 0.995d)
        assert p.size() == 1
        assert p[0].contains('no F1')
    },

    'a null threshold disables that check': {
        assert Happy.check([SNP: 0.1d], null, null) == []
    },

    'describe renders NaN as n/a rather than a number': {
        assert Happy.describe([SNP: Double.NaN]).contains('n/a')
    },

    'flag treats the string "false" as false': {
        assert GenomicsToolkit.flag('false') == false
        assert GenomicsToolkit.flag('FALSE') == false
        assert GenomicsToolkit.flag(' false ') == false
    },

    'flag treats "true" and real booleans correctly': {
        assert GenomicsToolkit.flag('true')
        assert GenomicsToolkit.flag(true)
        assert GenomicsToolkit.flag(false) == false
    },

    'parseRow accepts a single-end fastq row': {
        def out = Samplesheet.parseRow([sample: 'S1', platform: 'ont', fastq_1: touch.call('r1.fastq.gz')], 'ont')
        assert out[0].id == 'S1'
        assert out[0].single_end
        assert out[0].input_type == 'fastq'
        assert out[1].size() == 1
    },

    'parseRow accepts paired fastq for ilmn': {
        def out = Samplesheet.parseRow([sample: 'S2', platform: 'ilmn',
                                        fastq_1: touch.call('p1.fastq.gz'),
                                        fastq_2: touch.call('p2.fastq.gz')], 'ilmn')
        assert !out[0].single_end
        assert out[1].size() == 2
    },

    'parseRow rejects paired fastq for a long-read platform': {
        throwsOf.call(IllegalArgumentException, {
            Samplesheet.parseRow([sample: 'S3', platform: 'ont',
                                  fastq_1: touch.call('l1.fastq.gz'),
                                  fastq_2: touch.call('l2.fastq.gz')], 'ont')
        })
    },

    'parseRow treats a bam row as analysis-ready': {
        def out = Samplesheet.parseRow([sample: 'S4', platform: 'ilmn', bam: touch.call('in.bam')], 'ilmn')
        assert out[0].input_type == 'bam'
        assert out[0].single_end
        assert out[1].size() == 1
    },

    'parseRow rejects fastq_1 and bam together': {
        throwsOf.call(IllegalArgumentException, {
            Samplesheet.parseRow([sample: 'S5', platform: 'ilmn',
                                  fastq_1: touch.call('b1.fastq.gz'),
                                  bam: touch.call('b1.bam')], 'ilmn')
        })
    },

    'parseRow requires one of fastq_1 or bam': {
        throwsOf.call(IllegalArgumentException, { Samplesheet.parseRow([sample: 'S6', platform: 'ilmn'], 'ilmn') })
    },

    'parseRow rejects fastq_2 alongside bam': {
        throwsOf.call(IllegalArgumentException, {
            Samplesheet.parseRow([sample: 'S7', platform: 'ilmn',
                                  bam: touch.call('c.bam'),
                                  fastq_2: touch.call('c2.fastq.gz')], 'ilmn')
        })
    },

    'parseRow requires a sample id': {
        throwsOf.call(IllegalArgumentException, {
            Samplesheet.parseRow([sample: '  ', platform: 'ont', fastq_1: touch.call('d.fastq.gz')], 'ont')
        })
    },

    'parseRow rejects an unknown platform': {
        throwsOf.call(IllegalArgumentException, {
            Samplesheet.parseRow([sample: 'S8', platform: 'pacbio-rs', fastq_1: touch.call('e.fastq.gz')], 'ont')
        })
    },

    'parseRow falls back to the default platform': {
        def out = Samplesheet.parseRow([sample: 'S9', fastq_1: touch.call('f.fastq.gz')], 'hifi')
        assert out[0].platform == 'hifi'
    },

    'checkUnique rejects duplicate sample ids': {
        throwsOf.call(IllegalArgumentException, { Samplesheet.checkUnique(['A', 'B', 'A']) })
        assert Samplesheet.checkUnique(['A', 'B']) == 2
    },

    'mm2Preset maps each platform to its aligner preset': {
        assert Gpu.mm2Preset('ont') == 'map-ont'
        assert Gpu.mm2Preset('hifi') == 'map-hifi'
        assert Gpu.mm2Preset('ilmn') == 'sr'
    },

    'bindOrHide hides every device when gpu_call is off': {
        assert Gpu.bindOrHide(null, [gpu_call: false, gpu_binding: true]) == 'HIP_VISIBLE_DEVICES=-1'
        assert Gpu.bindOrHide(null, [gpu_call: 'false', gpu_binding: true]) == 'HIP_VISIBLE_DEVICES=-1'
    },

    'bindOrHide binds a device when gpu_call is on': {
        def p = [gpu_call: true, gpu_binding: true, gpus_per_task: 1, gpu_lock_dir: '/locks', gpu_binding_var: 'ROCR_VISIBLE_DEVICES']
        assert Gpu.bindOrHide(null, p) == Gpu.bind(null, p)
        assert Gpu.bindOrHide(null, p).startsWith('gpu-exec --slots 1 ')
    },

    // The image boundary is a deliberate decision, not an accident: everything
    // the pipeline runs lives in one image, except the validator. These three
    // cases pin that boundary so a stray prebuilt_image cannot quietly put a
    // component back onto a separately pulled artefact.
    'components in the image resolve to the unified image': {
        def p = registryParams.call()
        def img = Components.unified(p)
        ['minimap2', 'clair3', 'deepvariant', 'glnexus'].each {
            assert Components.image(it, p) == img : "${it} should resolve to ${img}"
        }
    },

    'happy stays out of the image so the accuracy gate is independent': {
        def p = registryParams.call()
        def happy = Components.image('happy', p)
        assert happy != Components.unified(p)
        assert !happy.contains('genomics-toolkit')
    },

    'a per-component override still wins over the unified image': {
        def p = registryParams.call()
        p.component_image_clair3 = 'my/dev-build:test'
        assert Components.image('clair3', p) == 'my/dev-build:test'
    },

    ]

    def failed = []
    cases.each { name, body ->
        try {
            body.call()
        }
        catch (Throwable t) {
            failed << "${name}: ${t.message}"
        }
    }

    tmp.deleteDir()

    failed.each { log.error "  FAIL  ${it}" }
    log.info "unit-results: total=${cases.size()} passed=${cases.size() - failed.size()} failed=${failed.size()}"
    if (failed)
        error("lib unit tests failed: ${failed.size()} of ${cases.size()}")
}
