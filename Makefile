# MIT License
#
# Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved.
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

SHELL        := /bin/bash
.DEFAULT_GOAL := help

ROOT         := $(CURDIR)
TOOLS        := $(ROOT)/.tools
JDK_HOME     := $(TOOLS)/jdk
NEXTFLOW     := $(TOOLS)/bin/nextflow
JDK_VERSION  ?= 17
NXF_VER      ?= 26.10.3
export NXF_VER

# The CLI needs 3.10+ for `X | None` annotations.
PYTHON       ?= python3

# hap.py is the one component not in the image, so its tag lives in the registry
# rather than being repeated wherever a target needs it.
HAPPY_IMAGE  ?= $(shell $(PYTHON) -c "import json;print(json.load(open('components/registry.json'))['components']['happy']['source']['prebuilt_image'])")

ARCH         ?= $(shell python3 -c "import json;print(json.load(open('components/registry.json'))['default_arch'])")
PROFILE      ?= docker,local
export NXF_HOME := $(TOOLS)/nxf
export JAVA_HOME := $(JDK_HOME)
export PATH := $(JDK_HOME)/bin:$(TOOLS)/bin:$(PATH)

.PHONY: help
help: ## show this help
	@awk 'BEGIN{FS=":.*##"; printf "\ngenomics-toolkit targets\n\n"} \
	     /^[a-zA-Z0-9_.-]+:.*##/ {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@echo ""

# ------------------------------------------------------------------ toolchain
.PHONY: tools
tools: $(JDK_HOME)/bin/java $(NEXTFLOW) ## install a local JDK + Nextflow (no sudo)
	@$(NEXTFLOW) -version

$(JDK_HOME)/bin/java:
	@echo ">> fetching Temurin JDK $(JDK_VERSION) into $(JDK_HOME)"
	@mkdir -p $(JDK_HOME)
	@curl -fsSL "https://api.adoptium.net/v3/binary/latest/$(JDK_VERSION)/ga/linux/x64/jdk/hotspot/normal/eclipse" \
		| tar -xz -C $(JDK_HOME) --strip-components=1

$(NEXTFLOW): $(JDK_HOME)/bin/java
	@echo ">> installing Nextflow $(NXF_VER)"
	@mkdir -p $(TOOLS)/bin
	@cd $(TOOLS)/bin && NXF_VER=$(NXF_VER) curl -fsSL https://get.nextflow.io | bash
	@chmod +x $(NEXTFLOW)

.PHONY: clean-tools
clean-tools: ## remove the local toolchain
	rm -rf $(TOOLS)

# ----------------------------------------------------------------------- data
.PHONY: testdata
testdata: tests/data/ref.fa ## generate the synthetic smoke-test dataset

tests/data/ref.fa:
	python3 tests/gen_testdata.py --outdir tests/data

# ---------------------------------------------------------------------- checks
.PHONY: lint
lint: tools ## parse-check every Nextflow script, helper and the registry
	@python3 -c "import json;json.load(open('components/registry.json'));print('registry ok')"
	@bash -n bin/gpu-exec bin/gpu-preflight && echo "bash helpers ok"
	@python3 -m py_compile genomics-toolkit tests/gen_testdata.py && echo "python ok"
	@$(NEXTFLOW) -quiet run . --help -profile test >/dev/null && echo "nextflow config ok"

.PHONY: stub
stub: tools testdata ## run the full DAG with stub tasks (no containers, no GPU)
	$(NEXTFLOW) run . -profile test,native --pipeline germline_lr -stub-run -ansi-log false

.PHONY: test
test: test-cli test-bin test-lib ## unit-test the CLI, bin/ and the lib/ helpers (no containers, no GPU)

.PHONY: test-cli
test-cli: ## unit-test the python CLI helpers
	@$(PYTHON) -m unittest discover -s tests/unit -q

.PHONY: test-bin
test-bin: ## unit-test bin/gpu-exec (no GPU: the topology is faked)
	@bash tests/unit/test_gpu_exec.sh

# Nextflow stages bin/ into every task container, so these scripts have to work
# on each base image the pipeline runs on -- not just on the host's bash.
.PHONY: test-bin-images
test-bin-images: ## run the bin/ tests inside every runtime base image
	@for img in $$(./genomics-toolkit image ref --target full) $(HAPPY_IMAGE); do \
	   printf '%s: ' "$$img"; \
	   out=$$(docker run --rm -v "$(ROOT):/w:ro" -w /w --entrypoint bash "$$img" \
	          tests/unit/test_gpu_exec.sh 2>&1) || { echo FAILED; echo "$$out" | tail -5; exit 1; }; \
	   echo "$$out" | tail -1; \
	 done

.PHONY: test-lib
test-lib: tools ## unit-test the Groovy helpers in lib/
	@out=$$($(NEXTFLOW) run tests/unit/lib_tests.nf -lib lib -ansi-log false 2>&1); st=$$?; \
	 echo "$$out" | grep -E "unit-results:|FAIL |ERROR ~" || echo "$$out" | tail -5; \
	 exit $$st

# Matches conf/test.config's outdir, which is where `smoke` looks for calls.
# The floors are deliberately slack: this catches a lane that has stopped
# calling, it does not measure accuracy. `make benchmark` does that against GIAB.
SMOKE_OUTDIR        ?= results-test
SMOKE_MIN_RECALL    ?= 0.90
SMOKE_MIN_PRECISION ?= 0.80

.PHONY: smoke
smoke: tools testdata ## run the long-read lane end to end and check calls against truth
	$(NEXTFLOW) run . -profile test,$(PROFILE) --pipeline germline_lr -ansi-log false
	@$(PYTHON) tests/check_calls.py --label "long read" \
	    --called $(SMOKE_OUTDIR)/variants/sampleA/merge_output.vcf.gz \
	    --truth tests/data/sampleA.truth.vcf \
	    --min-recall $(SMOKE_MIN_RECALL) --min-precision $(SMOKE_MIN_PRECISION)

# The short-read lane needs more memory than the long-read one (DeepVariant
# carries TensorFlow), which is why it is a separate target rather than folded
# into `smoke`.
SMOKE_SR_OUTDIR ?= results-test-sr

.PHONY: smoke-sr
smoke-sr: tools testdata ## run the short-read lane + joint genotyping and check calls against truth
	$(NEXTFLOW) run . -profile test,$(PROFILE) --pipeline germline_sr \
	    --input tests/data/samplesheet_sr.csv --platform ilmn --joint true \
	    --outdir $(SMOKE_SR_OUTDIR) -ansi-log false
	@for s in sampleB sampleC; do \
	   $(PYTHON) tests/check_calls.py --label "short read $$s" \
	     --called $(SMOKE_SR_OUTDIR)/variants/$$s/$$s.vcf.gz \
	     --truth tests/data/$$s.truth.vcf \
	     --min-recall $(SMOKE_MIN_RECALL) --min-precision $(SMOKE_MIN_PRECISION) || exit 1; \
	 done
	@$(PYTHON) tests/check_calls.py --label "joint cohort" \
	    --called $(SMOKE_SR_OUTDIR)/joint/cohort.vcf.gz \
	    --truth tests/data/sampleB.truth.vcf tests/data/sampleC.truth.vcf \
	    --min-recall $(SMOKE_MIN_RECALL) --min-precision $(SMOKE_MIN_PRECISION)

.PHONY: benchmark
benchmark: ## run both lanes against GIAB and enforce the measured F1 (LANES="ilmn ont" KEEP=1)
	@./tests/giab/benchmark.sh $(LANES) $(if $(KEEP),--keep,)

.PHONY: doctor
doctor: ## report local ROCm / container / Nextflow readiness
	@./genomics-toolkit doctor

# ------------------------------------------------------------------- the image
.PHONY: sources
sources: ## fetch component source. SRC=<dir> GIT_BASE=<org-url> SSH_KEY=<key>
	@./genomics-toolkit components sync $(if $(SRC),--src $(SRC),) \
		$(if $(GIT_BASE),--git-base $(GIT_BASE),) \
		$(if $(SSH_KEY),--ssh-key $(SSH_KEY),)

.PHONY: image
image: ## build the full self-contained image (needs the component images)
	./genomics-toolkit image build --target full --arch $(ARCH)

.PHONY: image-integration
image-integration: ## build only the integration layer (no component images needed)
	./genomics-toolkit image build --target integration --arch $(ARCH) $(if $(BASE),--base $(BASE),)

.PHONY: image-shell
image-shell: ## interactive shell in the image, with GPUs passed through
	@./genomics-toolkit image shell --arch $(ARCH)

.PHONY: components-list
components-list: ## show the components installed in the image
	@./genomics-toolkit components list --arch $(ARCH)

# ---------------------------------------------------------------------- misc
.PHONY: clean
clean: ## remove run outputs (keeps .tools and tests/data)
	rm -rf work results results-test .nextflow .nextflow.log*
