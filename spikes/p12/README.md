# P12 • A vCPU that lasts across pause and resume

Run `./run.sh`. It needs `blood` 0.0.29. The second half needs read-write
access to `/dev/kvm`. Without it the result is BLOCKED.

Phase 1 left `machine` with a vCPU that runs once: `Machine.run` creates it,
runs it and closes it, and KVM will not create the same vCPU number again in
that VM. A guest that was stopped cannot go on. Phase 2 needs a vCPU that
can be paused and resumed. This spike asks which shape gives one.

Two rules from [PKG-03](../../docs/evidence/pkg-03.md) frame it. A vCPU
borrows its VM, so a machine layer cannot hand one out. Running a vCPU takes
a `mut` borrow, so a layer cannot keep one as state and run it.

## Shapes

`shapes/` holds each candidate as stand-in types with the same ownership.
`base.blood` has the stand-ins. Each case is appended to it and checked.

| Case | Shape | Verdict |
| --- | --- | --- |
| `return_vcpu` | The layer hands the vCPU to the caller | refused |
| `mutex_shared`, `mutex_plain` | The layer keeps it in a mutex | refused |
| `cell_state` | The layer keeps it as state, and `run` takes no `mut` | accepted, at a cost |
| `closure` | One operation lends it to the caller's closure | accepted |
| `closure_keeps_vcpu` | That closure tries to keep it | refused |
| `closure_generic_failure` | That operation with a generic failure | refused |

The sixth shape is the one `app/` builds: one call owns the vCPU for its
whole life and another thread steers it. It needs no rule that the packages
do not already rely on.

## The session

`app/` uses the real `kvm` and `vmm_sys` packages. `run.sh` copies them from
`pkg/` into a scratch workspace beside the app.

- `rig.blood` is a small machine layer: the KVM device, one region of RAM
  and one VM with one slot.
- `session.blood` has `Control` and the session loop. A request changes one
  atomic word that holds what is wanted and a request count. Then it wakes
  the worker: with the stop signal of
  [ADR-0002](../../docs/adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md)
  for a worker in the guest, and with a token on a channel for a worker that
  is parked. A parked worker blocks on the channel. `pause` returns when the
  worker has acknowledged that request's number.
- `main.blood` runs it from another thread.

| Mode | What it does |
| --- | --- |
| `app pauses` | One session, paused and resumed 200 times, then stopped. The guest exits on every pass |
| `app spin` | The same 50 times with a guest that never exits, so only the signal gets the worker out |
| `app parked` | One session stopped while it is paused |
| `app lifecycles` | 50 sessions in one process, each paused three times, half of them stopped while paused |

During each pause the other thread waits and then checks that the guest
made no exit and that the worker did not enter it.

`lifecycles` also compares descriptor, mapping and thread counts with a
baseline. Under load the thread pool can add threads, which adds a few
mappings once. The runner accepts that and prints both numbers.

## Planted defects

Six edits to `session.blood`, each of which must make a run fail: no signal,
no wake for a resume, no wake for a stop, an acknowledged pause that goes on
running, a park with no acknowledgement, and a session that ends on the
first interrupted run. Four of them leave the run waiting, and the runner
stops it after 15 seconds.

The record is [docs/evidence/p12.md](../../docs/evidence/p12.md).
