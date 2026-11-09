#!/usr/bin/env bash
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
#
# Tests for bin/gpu-exec. No GPU required: GENOMICS_TOOLKIT_GPU_COUNT stands in
# for the KFD topology, so the locking logic is exercised on any machine.
#
# Written in bash rather than python because Nextflow stages bin/ into *every*
# task container, so these scripts have to work on each base image the pipeline
# runs on -- today Ubuntu 24.04 (bash 5.2) and hap.py's 18.04 (bash 4.4). The
# same file can therefore be run inside each of them:
#
#     tests/unit/test_gpu_exec.sh                      # host
#     docker run --rm -v "$PWD:/w" -w /w ubuntu:18.04 \
#         bash tests/unit/test_gpu_exec.sh             # oldest supported bash

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GPU_EXEC="$ROOT/bin/gpu-exec"

pass=0; fail=0
ok()   { pass=$((pass+1)); }
bad()  { fail=$((fail+1)); echo "  FAIL  $1"; [ -n "${2:-}" ] && echo "        $2"; }
check(){ # check <name> <expected> <actual>
    if [ "$2" = "$3" ]; then ok; else bad "$1" "expected [$2], got [$3]"; fi
}
contains(){ # contains <name> <needle> <haystack>
    case "$3" in *"$2"*) ok ;; *) bad "$1" "expected to contain [$2], got [$3]" ;; esac
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
LOCKS="$TMP/locks"

# Every run below is sandboxed onto a fake topology and its own lock dir.
run() { # run <ndev> [args...] -- <cmd...>
    local ndev="$1"; shift
    env -u ROCR_VISIBLE_DEVICES -u HIP_VISIBLE_DEVICES \
        GENOMICS_TOOLKIT_GPU_COUNT="$ndev" \
        "$GPU_EXEC" --lock-dir "$LOCKS" "$@"
}

echo "gpu-exec tests (bash ${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]})"

# ----------------------------------------------------------------- argument handling
out="$(run 1 --bogus -- true 2>&1)"; st=$?
check "unknown option is rejected" "1" "$st"
contains "unknown option names itself" "unknown option" "$out"

out="$(run 1 true 2>&1)"; st=$?
check "a missing -- is rejected" "1" "$st"

# --------------------------------------------------------------------- device binding
# The payload sees the variable, which is the whole point of the wrapper.
out="$(run 1 -- sh -c 'echo "$ROCR_VISIBLE_DEVICES"' 2>/dev/null)"
check "binds one device of one" "0" "$out"

out="$(run 4 --slots 2 -- sh -c 'echo "$ROCR_VISIBLE_DEVICES"' 2>/dev/null)"
check "binds two devices of four" "0,1" "$out"

out="$(run 2 --slots 9 -- sh -c 'echo "$ROCR_VISIBLE_DEVICES"' 2>/dev/null)"
check "more slots than devices clamps rather than hanging" "0,1" "$out"

out="$(run 1 --var HIP_VISIBLE_DEVICES -- sh -c 'echo "$HIP_VISIBLE_DEVICES"' 2>/dev/null)"
check "--var chooses the exported variable" "0" "$out"

# A stale downstream filter would re-narrow devices that ROCr has already
# renumbered from 0, so the wrapper has to clear it.
out="$(env -u ROCR_VISIBLE_DEVICES HIP_VISIBLE_DEVICES=7 GENOMICS_TOOLKIT_GPU_COUNT=1 \
       "$GPU_EXEC" --lock-dir "$LOCKS" -- sh -c 'echo "[${HIP_VISIBLE_DEVICES:-unset}]"' 2>/dev/null)"
check "a stale HIP_VISIBLE_DEVICES is cleared" "[unset]" "$out"

# An upstream fence (SLURM --gres, k8s device plugin) already narrowed the list.
out="$(env -u HIP_VISIBLE_DEVICES ROCR_VISIBLE_DEVICES=4,5,6 \
       "$GPU_EXEC" --lock-dir "$LOCKS" --slots 3 -- sh -c 'echo "$ROCR_VISIBLE_DEVICES"' 2>/dev/null)"
check "an existing ROCR_VISIBLE_DEVICES sets the device count" "0,1,2" "$out"

# ------------------------------------------------------------------------- lifetime
run 1 -- true >/dev/null 2>&1
out="$(run 1 -- sh -c 'echo "$ROCR_VISIBLE_DEVICES"' 2>/dev/null)"
check "the lock is released when the payload exits" "0" "$out"

out="$(run 1 -- sh -c 'exit 42' 2>/dev/null)"; st=$?
check "the payload's exit status is propagated" "42" "$st"

out="$(run 1 -- sh -c 'kill -TERM $$' 2>/dev/null)"; st=$?
check "a signalled payload reports its signal" "143" "$st"

# A crashed payload must not strand the device. The kernel drops the fd, but
# only because the wrapper exec()s rather than backgrounding the payload.
run 1 -- sh -c 'kill -KILL $$' >/dev/null 2>&1
out="$(run 1 -- sh -c 'echo "$ROCR_VISIBLE_DEVICES"' 2>/dev/null)"
check "a SIGKILLed payload does not strand the device" "0" "$out"

# ------------------------------------------------------------------ mutual exclusion
# The reason this wrapper exists: Nextflow's `accelerator` is only a scheduling
# request, so without the flock two tasks both initialise device 0.
log="$TMP/order.log"; : > "$log"
for _ in 1 2 3; do
    run 1 -- sh -c 'echo start >> '"$log"'; sleep 0.4; echo end >> '"$log" >/dev/null 2>&1 &
done
wait
interleaved=0
prev=""
while read -r line; do
    [ "$line" = "start" ] && [ "$prev" = "start" ] && interleaved=1
    prev="$line"
done < "$log"
check "three tasks on one device never overlap" "0" "$interleaved"
check "all three tasks still ran" "6" "$(wc -l < "$log" | tr -d ' ')"

# Two devices should admit two tasks at once -- otherwise the lock is correct
# but uselessly serialising the whole machine.
log2="$TMP/par.log"; : > "$log2"
start=$(date +%s)
for _ in 1 2; do
    run 2 -- sh -c 'sleep 1; echo done >> '"$log2" >/dev/null 2>&1 &
done
wait
elapsed=$(( $(date +%s) - start ))
if [ "$elapsed" -lt 2 ]; then ok; else
    bad "two devices run two tasks concurrently" "took ${elapsed}s, expected under 2s"
fi
check "both concurrent tasks completed" "2" "$(wc -l < "$log2" | tr -d ' ')"

# ---------------------------------------------------------------------------- timeout
mkdir -p "$LOCKS"
exec 9>"$LOCKS/gpu.0.lock"
flock -n 9 || { echo "  (could not take the holding lock; skipping timeout case)"; }
out="$(run 1 --timeout 1 -- true 2>&1)"; st=$?
exec 9>&-
check "waiting on a busy device times out" "1" "$st"
contains "the timeout explains itself" "timed out" "$out"

# --------------------------------------------------------------------- pass-through
# With binding disabled the wrapper must still run the payload, not swallow it.
out="$(env -u ROCR_VISIBLE_DEVICES GENOMICS_TOOLKIT_GPU_COUNT=1 \
       "$GPU_EXEC" --lock-dir "" -- echo hello 2>/dev/null)"
check "an empty lock dir falls through to the payload" "hello" "$out"

echo "gpu-exec-results: total=$((pass+fail)) passed=${pass} failed=${fail}"
[ "$fail" -eq 0 ]
