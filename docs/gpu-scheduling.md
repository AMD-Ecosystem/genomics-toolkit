# GPU scheduling and device binding

Three separate problems get conflated whenever people wire GPUs into a workflow
engine. `genomics-toolkit` keeps them apart.

## 1. Request — telling the scheduler you need a GPU

```groovy
process {
    withLabel: gpu {
        accelerator = [ request: params.gpus_per_task, type: 'amd.com/gpu' ]
    }
}
```

What this actually does depends entirely on the executor:

| Executor | Effect of `accelerator` |
|---|---|
| `k8s` | emits `resources.limits."amd.com/gpu"`; the AMD device plugin injects `/dev/kfd` + `/dev/dri` and fences the container to exactly those devices |
| `awsbatch`, `google-batch` | mapped to the platform's accelerator field |
| `slurm` | **ignored** — Nextflow does not translate it to `--gres` |
| `local` | **ignored entirely** |

So `conf/executors/slurm.config` adds `--gres=gpu:N` explicitly, and the local
executor needs something else entirely (see §3).

## 2. Access — letting the container see the devices

Applied on the `gpu` label only, so CPU-only tasks can schedule onto CPU nodes:

```
docker/podman  --device=/dev/kfd --device=/dev/dri --group-add=video
               --group-add=render --ipc=host --security-opt seccomp=unconfined
singularity    --rocm              (injects host ROCm libs + device nodes)
k8s            nothing — the device plugin does it
native         nothing — host ROCm stack
```

`--ipc=host` matters for multi-process payloads (DeepVariant's sharded
`make_examples`) that use shared memory larger than Docker's default 64 MB.

## 3. Binding — making sure two tasks do not share one device

This is the part that is usually missing.

With `--gpu_maxforks 4` on a 4-GPU node, Nextflow will happily run four GPU
tasks at once — and all four will initialise device 0, because nothing told them
otherwise. You get 4× memory pressure on one GPU and three idle GPUs.

`bin/gpu-exec` fixes this:

```bash
gpu-exec --slots 1 --lock-dir /tmp/genomics-toolkit-gpu-locks --var ROCR_VISIBLE_DEVICES -- minimap2 ...
```

1. Count visible devices from KFD sysfs (`simd_count > 0`), honouring any
   upstream filter already in `ROCR_VISIBLE_DEVICES`.
2. For each index, open `gpu.$i.lock` on an **explicit** fd number and try
   `flock -n`. Explicit fds (`exec 200>file`) are not close-on-exec in bash,
   unlike the `exec {fd}>file` form — this is what lets the lock survive `exec`.
3. If fewer than `--slots` locks were taken, release all of them and retry with
   jitter. Releasing partial sets prevents deadlock between two multi-GPU tasks.
4. Export `ROCR_VISIBLE_DEVICES=<held>`, unset `HIP_VISIBLE_DEVICES` and
   `CUDA_VISIBLE_DEVICES`, then `exec` the payload.

The kernel releases the locks when the process exits — including on `SIGKILL`,
an OOM kill, or a Nextflow task cancellation. There is no cleanup path to get
wrong.

### Why `ROCR_VISIBLE_DEVICES` and not `HIP_VISIBLE_DEVICES`

`ROCR_VISIBLE_DEVICES` filters at the ROCr runtime level, below HIP. It therefore
applies to everything — HIP, PyTorch, TensorFlow, `rocminfo`, and non-HIP ROCm
code — and the selected devices are renumbered from 0. Setting both variables
double-filters and selects the wrong device, so `gpu-exec` unsets the others.

### Lock directory placement

The lock directory is node-local (`/tmp/genomics-toolkit-gpu-locks`) by design. GPU
contention is a per-node property; putting the locks on a shared filesystem
would make `flock` serialise tasks running on *different* nodes, and `flock` over
NFS is unreliable anyway.

On a multi-tenant node, give each user their own:

```bash
--gpu_lock_dir /tmp/genomics-toolkit-gpu-locks-$USER
```

### When binding is skipped

`Gpu.bind()` returns an empty prefix when:

- `--gpu_binding false`, or
- the executor already fences devices (`k8s`, `awsbatch`, `google-batch`).

`gpu-exec` additionally degrades to a plain `exec` if `flock` is unavailable in
the image, so a missing util-linux never breaks a run — it only loses isolation.

## 4. Preflight

`bin/gpu-preflight` runs as the first GPU-labelled process, inside the same
container and under the same device filter as the real payloads, and reports:

```json
{ "ok": true, "gpu_count": 1, "archs": ["gfx950"], "rocm_version": "10.0.0",
  "agents": [ { "index": 0, "arch": "gfx950", "name": "AMD Instinct MI355X" } ] }
```

With `--rocm_strict` (default) a run fails immediately if no GPU is visible or
the arch is outside the allow-list, instead of silently falling back to CPU and
finishing 30× slower.

## Sizing

```bash
./genomics-toolkit doctor       # prints suggested --gfx_arch and --gpu_maxforks
```

Rules of thumb:

- `gpu_maxforks = n_gpus / gpus_per_task`.
- Clair3 and DeepVariant have a long CPU-bound preprocessing phase; with one GPU
  it is usually better to raise `--num_shards`/threads than to run two samples
  concurrently.
- minimap2-GPU holds the device for the whole alignment, so it binds cleanly at
  one sample per GPU.
