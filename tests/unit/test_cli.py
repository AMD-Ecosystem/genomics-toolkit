#!/usr/bin/env python3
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

"""Unit tests for the pure helpers in the `genomics-toolkit` CLI.

Nothing here starts a container, touches a GPU or reaches the network: these
cover the string and path logic that decides *what* would be run. That logic is
worth pinning because it is edited far more often than it is exercised -- a
wrong clone url or image tag does not fail until someone is halfway through a
multi-hour build.

Run with:    python3 -m unittest discover -s tests/unit -v
"""

import contextlib
import errno
import io
import os
import re
import shlex
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]


def _load_cli():
    """The CLI is `genomics-toolkit`: hyphenated and extensionless, so it is not
    importable by name. It guards its entrypoint, so importing has no effect.

    Compiled straight from source rather than via SourceFileLoader, which
    consults __pycache__ and validates it on (mtime-in-seconds, size). An edit
    that keeps the file the same size and lands in the same second as the
    previous run is then silently ignored, and the suite tests the old code.
    That is rare by hand but routine under a loop, and it fails in the most
    misleading direction: green on code that is not there.
    """
    path = ROOT / "genomics-toolkit"
    mod = types.ModuleType("gt_cli")
    mod.__file__ = str(path)
    exec(compile(path.read_text(), str(path), "exec"), mod.__dict__)
    return mod


cli = _load_cli()


class EnvIsolated(unittest.TestCase):
    """resolve_origin and python_version read the environment, and a leaked
    GENOMICS_TOOLKIT_* from the developer's shell would otherwise decide the
    result of a test."""

    def setUp(self):
        self._saved = {k: v for k, v in os.environ.items()
                       if k.startswith("GENOMICS_TOOLKIT_")}
        for k in self._saved:
            del os.environ[k]

    def tearDown(self):
        for k in [k for k in os.environ if k.startswith("GENOMICS_TOOLKIT_")]:
            del os.environ[k]
        os.environ.update(self._saved)


REG = {
    "image": {"name": "rocm/genomics-toolkit", "version": "26.11"},
    "rocm_default": "10.0",
    "python_default": "3.12",
    "source_defaults": {
        "root": "components/src",
        "git_base": "https://github.com/AMD-Ecosystem",
    },
    "components": {
        "minimap2": {"source": {"repo": "minimap2", "ref": "amd-develop", "dir": "minimap2"}},
        "clair3": {"source": {"url": "https://github.com/HKU-BAL/Clair3",
                              "ref": "main", "dir": "clair3"}},
    },
}


class ResolveOrigin(EnvIsolated):
    def test_repo_component_sits_under_the_default_org(self):
        url, ref = cli.resolve_origin(REG, "minimap2", None)
        self.assertEqual(url, "https://github.com/AMD-Ecosystem/minimap2")
        self.assertEqual(ref, "amd-develop")

    def test_git_base_argument_redirects_the_org(self):
        url, _ = cli.resolve_origin(REG, "minimap2", "git@internal:mirror")
        self.assertEqual(url, "git@internal:mirror/minimap2")

    def test_git_base_env_is_used_when_no_argument_is_given(self):
        os.environ["GENOMICS_TOOLKIT_GIT_BASE"] = "https://example.invalid/org"
        url, _ = cli.resolve_origin(REG, "minimap2", None)
        self.assertEqual(url, "https://example.invalid/org/minimap2")

    def test_argument_beats_the_environment(self):
        os.environ["GENOMICS_TOOLKIT_GIT_BASE"] = "https://example.invalid/env"
        url, _ = cli.resolve_origin(REG, "minimap2", "https://example.invalid/arg")
        self.assertEqual(url, "https://example.invalid/arg/minimap2")

    def test_a_trailing_slash_does_not_double_up(self):
        url, _ = cli.resolve_origin(REG, "minimap2", "https://example.invalid/org/")
        self.assertEqual(url, "https://example.invalid/org/minimap2")

    def test_a_pinned_url_ignores_the_org(self):
        """Upstream projects live outside the org, so --git-base must not drag
        them along with it."""
        url, ref = cli.resolve_origin(REG, "clair3", "https://example.invalid/org")
        self.assertEqual(url, "https://github.com/HKU-BAL/Clair3")
        self.assertEqual(ref, "main")

    def test_per_component_ref_override(self):
        """A mirror does not always keep the branch name, which is the whole
        reason this override exists."""
        os.environ["GENOMICS_TOOLKIT_REF_MINIMAP2"] = "release/2026.11"
        url, ref = cli.resolve_origin(REG, "minimap2", None)
        self.assertEqual(ref, "release/2026.11")
        self.assertEqual(url, "https://github.com/AMD-Ecosystem/minimap2")

    def test_ref_override_also_applies_to_pinned_urls(self):
        os.environ["GENOMICS_TOOLKIT_REF_CLAIR3"] = "v1.0.0"
        _, ref = cli.resolve_origin(REG, "clair3", None)
        self.assertEqual(ref, "v1.0.0")

    def test_the_override_is_keyed_per_component(self):
        os.environ["GENOMICS_TOOLKIT_REF_CLAIR3"] = "v1.0.0"
        _, ref = cli.resolve_origin(REG, "minimap2", None)
        self.assertEqual(ref, "amd-develop", "clair3's override leaked onto minimap2")

    def test_per_component_repo_override(self):
        """A mirror does not always keep the repository name either."""
        os.environ["GENOMICS_TOOLKIT_REPO_MINIMAP2"] = "mm2-mirror"
        url, ref = cli.resolve_origin(REG, "minimap2", "https://example.invalid/org")
        self.assertEqual(url, "https://example.invalid/org/mm2-mirror")
        self.assertEqual(ref, "amd-develop")

    def test_repo_override_does_not_touch_a_pinned_url(self):
        os.environ["GENOMICS_TOOLKIT_REPO_CLAIR3"] = "clair3-mirror"
        url, _ = cli.resolve_origin(REG, "clair3", None)
        self.assertEqual(url, "https://github.com/HKU-BAL/Clair3")

    def test_the_shipped_registry_resolves_every_component_it_claims(self):
        """Guards the real file, not the fixture: a repo/url typo there is only
        discovered at clone time otherwise."""
        reg = cli.registry()
        for name, spec in reg["components"].items():
            src = spec.get("source", {})
            if not (src.get("repo") or src.get("url")):
                continue
            with self.subTest(component=name):
                url, ref = cli.resolve_origin(reg, name, None)
                self.assertTrue(url.startswith(("http", "git@")), f"{name}: odd url {url}")
                self.assertTrue(ref, f"{name}: empty ref")


class UnifiedImage(unittest.TestCase):
    def test_tag_is_the_toolkit_version(self):
        self.assertEqual(cli.unified_image(REG), "rocm/genomics-toolkit:26.11")

    def test_mirror_keeps_a_plain_namespace(self):
        """`rocm/` is a namespace, not a registry host, so it must survive the
        rewrite -- dropping it would point at a different image."""
        self.assertEqual(cli.unified_image(REG, mirror="reg.internal:5000"),
                         "reg.internal:5000/rocm/genomics-toolkit:26.11")

    def test_mirror_replaces_an_existing_registry_host(self):
        reg = {**REG, "image": {"name": "ghcr.io/acme/genomics-toolkit", "version": "26.11"}}
        self.assertEqual(cli.unified_image(reg, mirror="reg.internal"),
                         "reg.internal/acme/genomics-toolkit:26.11")

    def test_the_cli_and_the_pipeline_agree_on_the_image(self):
        """Components.groovy carries a second copy of this logic. If the two
        drift, the CLI builds one tag and Nextflow pulls another."""
        groovy = (ROOT / "lib" / "Components.groovy").read_text()
        self.assertIn('def ref = "${img.name}:${img.version}"\n', groovy,
                      "Components.unified() no longer matches unified_image()")


class SmallHelpers(unittest.TestCase):
    def test_tag_safe_flattens_a_multi_arch_list(self):
        """GFX_ARCH is ';'-separated, which is not legal in a docker tag."""
        self.assertEqual(cli.tag_safe("gfx942;gfx950"), "gfx942_gfx950")
        self.assertEqual(cli.tag_safe("gfx942"), "gfx942")

    def test_component_tag(self):
        self.assertEqual(cli.component_tag("clair3", "gfx942;gfx950"),
                         "genomics-toolkit-component/clair3:gfx942_gfx950")

    def test_decode_gfx_handles_the_hex_digits(self):
        """The minor/stepping nibbles are hex: gfx90a is not gfx9010."""
        self.assertEqual(cli._decode_gfx(90402), "gfx942")
        self.assertEqual(cli._decode_gfx(90500), "gfx950")
        self.assertEqual(cli._decode_gfx(90010), "gfx90a")


class DetectGpus(unittest.TestCase):
    def test_a_gpu_the_job_may_not_read_is_skipped(self):
        """The driver lists every GPU on the host but refuses reads for the
        ones a scheduler did not grant to this job."""
        with tempfile.TemporaryDirectory() as tmp:
            nodes = Path(tmp)
            for name in ("1", "2"):
                (nodes / name).mkdir()
                (nodes / name / "properties").write_text(
                    "simd_count 256\ngfx_target_version 90500\n")
            denied = nodes / "1" / "properties"
            real_read_text = Path.read_text

            # Raised by hand: root, which containers run as, can read any file mode.
            def read_text(path, *args, **kwargs):
                if path == denied:
                    raise PermissionError(errno.EPERM, "Operation not permitted")
                return real_read_text(path, *args, **kwargs)

            with mock.patch.object(cli, "KFD_NODES", nodes), \
                    mock.patch.object(Path, "read_text", read_text):
                gpus = cli.detect_gpus()
        self.assertEqual([(g["index"], g["arch"]) for g in gpus], [(0, "gfx950")])


def _gpu(index, arch):
    return {"index": index, "arch": arch, "name": "", "vram_gb": 0.0}


class MixedHost(unittest.TestCase):
    """A node can expose an integrated GPU next to the Instinct one. The image
    has nothing built for it, so it must decide neither the arch nor how many
    GPU tasks run at once."""

    INSTINCT_AND_INTEGRATED = [_gpu(0, "gfx942"), _gpu(1, "gfx1036")]

    def nextflow_args(self, argv, gpus):
        """The nextflow command a dry run prints, as a token list."""
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as tmp:
            args = cli.build_parser().parse_args(argv + ["--outdir", tmp, "--dry-run"])
            args.passthrough = []
            with mock.patch.object(cli, "detect_gpus", return_value=gpus), \
                    mock.patch.object(cli, "nextflow_bin", return_value="nextflow"), \
                    contextlib.redirect_stdout(out):
                self.assertEqual(args.func(args), 0)
        line = [l for l in out.getvalue().splitlines() if " run " in l][-1]
        return shlex.split(line)

    def value_of(self, tokens, flag):
        return tokens[tokens.index(flag) + 1] if flag in tokens else None

    def test_an_unsupported_gpu_is_left_out(self):
        usable = cli.usable_gpus(self.INSTINCT_AND_INTEGRATED, cli.registry())
        self.assertEqual([g["arch"] for g in usable], ["gfx942"])

    def test_a_host_with_no_supported_gpu_keeps_what_it_has(self):
        """Otherwise the run starts with no arch and the preflight has nothing
        to report against."""
        gpus = [_gpu(0, "gfx1036")]
        self.assertEqual(cli.usable_gpus(gpus, cli.registry()), gpus)

    def test_a_pipeline_run_uses_the_instinct_gpu(self):
        tokens = self.nextflow_args(["germline-lr", "--input", "s.csv"],
                                    self.INSTINCT_AND_INTEGRATED)
        self.assertEqual(self.value_of(tokens, "--gfx_arch"), "gfx942")
        self.assertEqual(self.value_of(tokens, "--gpu_maxforks"), "1")

    def test_the_single_sample_form_uses_the_instinct_gpu(self):
        tokens = self.nextflow_args(["germline", "--ref", "ref.fa", "--in-bam", "s.bam"],
                                    self.INSTINCT_AND_INTEGRATED)
        self.assertEqual(self.value_of(tokens, "--gfx_arch"), "gfx942")
        self.assertEqual(self.value_of(tokens, "--gpu_maxforks"), "1")

    def test_two_supported_archs_still_need_a_choice(self):
        args = cli.build_parser().parse_args(["germline-lr", "--input", "s.csv", "--dry-run"])
        args.passthrough = []
        with mock.patch.object(cli, "detect_gpus",
                               return_value=[_gpu(0, "gfx942"), _gpu(1, "gfx950")]):
            with self.assertRaises(SystemExit) as stop:
                args.func(args)
        self.assertIn("--gfx-arch", str(stop.exception))

    def test_doctor_suggests_the_instinct_gpu(self):
        out = io.StringIO()
        with mock.patch.object(cli, "detect_gpus", return_value=self.INSTINCT_AND_INTEGRATED), \
                contextlib.redirect_stdout(out):
            cli.cmd_doctor(None)
        self.assertIn("--gfx_arch gfx942", out.getvalue())
        self.assertIn("--gpu_maxforks 1", out.getvalue())


class PythonVersion(EnvIsolated):
    def test_falls_back_to_the_registry(self):
        self.assertEqual(cli.python_version(REG), "3.12")

    def test_env_overrides_the_registry(self):
        os.environ["GENOMICS_TOOLKIT_PYTHON"] = "3.13"
        self.assertEqual(cli.python_version(REG), "3.13")

    def test_argument_beats_the_environment(self):
        os.environ["GENOMICS_TOOLKIT_PYTHON"] = "3.13"

        class Args:
            python = "3.11"

        self.assertEqual(cli.python_version(REG, Args()), "3.11")


class BuildArgWiring(unittest.TestCase):
    """The CLI passes component tags as --build-arg <NAME>_IMAGE. Every way this
    chain can break is silent: docker accepts a --build-arg nothing declares,
    and ignores an ARG nothing references. Either way the build falls back to
    the Dockerfile default and the registry stops deciding anything, with no
    message to say so."""

    DOCKERFILE = (ROOT / "containers" / "Dockerfile").read_text()

    def image_arg_components(self):
        """Components whose tag cmd_image passes: built here, or copied from an
        upstream image the registry names."""
        return [n for n, s in cli.registry()["components"].items()
                if s.get("source", {}).get("from_image")
                or s.get("source", {}).get("build") == "dockerfile"]

    def test_the_arg_is_declared(self):
        names = self.image_arg_components()
        self.assertTrue(names, "no component takes an image build-arg; test has gone stale")
        for n in names:
            with self.subTest(component=n):
                self.assertRegex(self.DOCKERFILE, rf"(?m)^ARG {n.upper()}_IMAGE\b")

    def args_deciding_a_from(self):
        """ARG names that decide a FROM, directly or via another ARG's default.

        `ARG BUILDER_IMAGE=${CLAIR3_IMAGE}` over `FROM ${BUILDER_IMAGE}` is a
        real seam: --build-arg CLAIR3_IMAGE still changes the image pulled.
        """
        reaching = set(re.findall(r"(?m)^FROM \$\{([A-Z0-9_]+)\}", self.DOCKERFILE))
        aliases = re.findall(r"(?m)^ARG ([A-Z0-9_]+)=\$\{([A-Z0-9_]+)\}", self.DOCKERFILE)
        changed = True
        while changed:
            changed = False
            for name, source in aliases:
                if name in reaching and source not in reaching:
                    reaching.add(source)
                    changed = True
        return reaching

    def test_the_arg_is_consumed_by_a_from(self):
        """Declaring it is not enough. Hardcode the FROM and the ARG is still
        declared, the build-arg still accepted, and nothing uses it -- which is
        the exact symptom this guards against."""
        reaching = self.args_deciding_a_from()
        for n in self.image_arg_components():
            with self.subTest(component=n):
                self.assertIn(f"{n.upper()}_IMAGE", reaching,
                              f"{n.upper()}_IMAGE decides no FROM, so the registry "
                              f"tag for '{n}' is silently ignored")

    def test_no_image_arg_is_left_dangling(self):
        """The reverse direction: an ARG *_IMAGE nobody references is dead weight
        that still reads like a working seam."""
        declared = set(re.findall(r"(?m)^ARG ([A-Z0-9_]+_IMAGE)\b", self.DOCKERFILE))
        self.assertTrue(declared)
        for arg in sorted(declared):
            with self.subTest(arg=arg):
                self.assertTrue(re.search(rf"\$\{{{arg}\}}", self.DOCKERFILE),
                                f"{arg} is declared but never referenced")


class SourceDir(unittest.TestCase):
    def test_a_relative_root_resolves_against_the_repo(self):
        """Otherwise the answer depends on the caller's cwd."""
        self.assertEqual(cli.source_dir(REG, "minimap2"),
                         ROOT / "components" / "src" / "minimap2")

    def test_an_absolute_root_is_honoured(self):
        self.assertEqual(cli.source_dir(REG, "minimap2", root="/scratch/src"),
                         Path("/scratch/src/minimap2"))


if __name__ == "__main__":
    unittest.main()
