---
id: INV-0006
title: "Compare BloodVM and Bloodboxer with blood-vmm"
status: Concluded
author: Donald Gifford
created: 2026-12-31
---

<!-- markdownlint-disable-file MD025 MD041 -->

# INV-0006: Compare BloodVM and Bloodboxer with blood-vmm

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Question](#question)
- [Hypothesis](#hypothesis)
- [Context](#context)
- [Approach](#approach)
- [Environment](#environment)
- [Findings](#findings)
  - [What BloodVM is](#what-bloodvm-is)
  - [Where the two differ](#where-the-two-differ)
  - [What it shows about our open capabilities](#what-it-shows-about-our-open-capabilities)
  - [What it shows about the phases ahead](#what-it-shows-about-the-phases-ahead)
  - [Bloodboxer, the wrapped route](#bloodboxer-the-wrapped-route)
  - [What the upgrade to 0.0.28 asks of us](#what-the-upgrade-to-0028-asks-of-us)
  - [Outcome: upgraded to 0.0.29](#outcome-upgraded-to-0029)
  - [Logging, tracing and OpenTelemetry](#logging-tracing-and-opentelemetry)
  - [What was not checked](#what-was-not-checked)
- [Conclusion](#conclusion)
- [Recommendation](#recommendation)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:question:start-->
## Question

BloodVM and Bloodboxer are two other virtual machine monitors written in Blood. BloodVM is nearly all Blood. Bloodboxer puts the Linux boundary in C. Does either answer any capability that [INV-0005](0005-classify-each-package-as-pure-blood-or-wrapped.md) still lists as Unknown, and does either do anything blood-vmm should take up or should decide against?

A second question rides along, because the answers meet in the same spikes: what does the move from Blood 0.0.26 to 0.0.28, the newest release, ask of this repository, and how should blood-vmm report what it does, given that Blood ships a logging service and an OpenTelemetry package?

<!--docz:question:end-->

<!--docz:hypothesis:start-->
## Hypothesis

A monitor that boots Linux with virtio devices must already have an answer for shared-memory ordering, an event loop, threads and signals. Those are C07 to C10 in INV-0005. Its answers will be leads for our experiments and not evidence, because it pins an older compiler and its goals differ from ours.

<!--docz:hypothesis:end-->

<!--docz:context:start-->
## Context

**Triggered by:** [INV-0005](0005-classify-each-package-as-pure-blood-or-wrapped.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md)

[INV-0002](0002-evaluate-blood-and-rust-vmm-precedents.md) evaluated precedents in Blood's own sources and in rust-vmm. BloodVM was first committed on 2026-12-26, after that work, and is the first other monitor in Blood we know of. INV-0005 has two capabilities at Unknown, C09 and C10, and six packages that wait on them or on Phase 3.

<!--docz:context:end-->

<!--docz:approach:start-->
## Approach

1. Clone BloodVM at a fixed commit, outside this repository.
2. Read its four documents and the files that hold the host boundary: `host/kvm.blood`, `host/ram.blood`, `host/cpu.blood`, `host/streams.blood`, `bloodvm/cpus.blood`, `vmm/ram.blood`, `vmm/virtio/queue.blood`, `vmm/x86/kernel.blood` and the manifests.
3. Set each finding against a row of INV-0005 or a task of IMPL-0002.
4. Look up each standard library symbol it relies on with `blood show --docs` on our compiler.

5. Fetch the 0.0.27 and 0.0.28 releases with `just blood-docs`, read each one's `UPGRADE.md` and `api-diff.txt`, and search this repository for each construct they say changed.

6. Clone Bloodboxer at a fixed commit and read its development notes, `kvm_linux.c`, `smp_linux.h`, `ownership.blood`, `device_io.blood`, `memory.blood`, `machine.blood`, its two check scripts and its workflow.

Nothing of BloodVM or Bloodboxer was built or run. Neither newer toolchain was installed, so nothing here was compiled with one.

<!--docz:approach:end-->

<!--docz:environment:start-->
## Environment

| Component | Version / Value |
| --- | --- |
| BloodVM | 0.2.0, commit `d30edcd`, <https://github.com/Deepam02/bloodvm>, MIT |
| BloodVM's compiler | Blood 0.0.23 |
| Bloodboxer | commit `814c3ef`, <https://github.com/Shelter41/bloodboxer>, Apache 2.0 |
| Bloodboxer's compiler | Blood 0.0.25 |
| Our compiler | Blood 0.0.26 (9278c48e) |
| Upgrade target | Blood 0.0.28, commit `c3b7430`, by way of 0.0.27, commit `635fdfc`. Docs and notes read, toolchains not installed |
| Read on | 2026-12-31. Brought up to date with PKG-08 and P14, which merged the same day |

<!--docz:environment:end-->

<!--docz:findings:start-->
## Findings

### What BloodVM is

BloodVM is one program that speaks Firecracker's API. It is not a set of packages after rust-vmm.

| | BloodVM | blood-vmm |
| --- | --- | --- |
| Goal | A Firecracker-compatible monitor | Reusable KVM packages |
| Packages | `vmm` for models, `host` for the host boundary, `bloodvm` for the program, plus a jailer and a filter compiler | Eight packages, each tested by itself |
| Blood source | About 25,600 lines, 344 unit tests, 36 shell suites | About 6,600 lines, 140 unit tests |
| Hosts | KVM on x86-64 and arm64, Hypervisor.framework on macOS | KVM on x86_64 |
| Guest | Linux, up to 64 vCPUs | Real-mode guests, one vCPU |
| Devices | Virtio block, network, vsock, entropy, balloon and persistent memory, over MMIO or PCI | A serial port and an i8042, with no interrupt controller |
| C in the link | One file, `host/clean.c` | None |

Its status page says it runs on nested KVM only. Bare metal and Intel processors are untested.

### Where the two differ

**KVM structures.** BloodVM declares no layouts. A structure goes to `ioctl` as an array of `u64` words through a variadic binding, with fields packed by shifts, and the run page is read at offsets written as constants. Our `kvm_bindings` holds `@repr(C)` layouts that are generated from the kernel headers since [PKG-08](../evidence/pkg-08.md), and CI checks that the file is what the generator prints. Their way is shorter and has no check that a field is where the code says.

**Ownership.** Their `Vm`, `Memory` and `Region` are `Copy` structures of descriptors and addresses. `linear` is on eight top-level handles, such as the one that holds the vCPU threads. Nothing in the types stops a vCPU outliving its VM, or RAM being unmapped under a slot. PKG-03 found that defect in our own code and the types now refuse it.

**Where the purity line runs.** Their `vmm` package has `caps: []` and no `ffi` block, so the compiler rejects any host access from a device model. A model reaches guest memory through a service, `vmm.Ram`, by guest address only. The live layer checks the range and the alignment and turns the address into a pointer. The test layer is a byte buffer. This is our fake-host pattern, applied to guest memory and to every device.

**What needed C.** Three things, all in one file:

- An arm64 cache-flush instruction, for device registers the guest reads without leaving. Not needed on x86_64.
- A static integer with atomic access that a signal handler can read. Their comment says Blood has no variable a handler could look into.
- A cached thread ID, so the handler makes no system call that a seccomp filter could forbid.

The second and third only matter with a signal handler that does work. ADR-0002 has no handler, so neither applies to us today.

### What it shows about our open capabilities

| Capability | INV-0005 | What BloodVM does | On 0.0.26 |
| --- | --- | --- | --- |
| C07, a dedicated thread | Pure with a pool thread. Dedicated thread untested | `std.sys.Thread.spawn` with a name and a stack size, one per vCPU | The symbol exists. Untried here |
| C08, the handler path | Pure with a signal mask. Handler untried | An empty `@c_fn(..., signal_safe: true)` handler set with `signal`. A kick sets `immediate_exit` on the run page and then calls `pthread_kill` | Untried here |
| C09, ordering on mapped memory | Unknown | A plain `std.ffi.Ptr.read` followed by `std.sync.fence(.Acquire)`, and a fence before a plain write, inside `@c_fn` helpers that an `extern service` calls back | `std.sync.fence` exists. `std.rt.atomic_load_at` exists too. Neither is tried from our packages |
| C10, epoll and eventfd | Unknown | `std.os.EpollSys` directly for epoll and eventfd, and a libc `poll` binding for pipes. No timerfd seen | `std.os.EpollSys` exists with `epoll_create1`, `epoll_ctl`, `epoll_wait` and `eventfd`. Untried here |

On C09, a fenced plain access is weaker than an atomic one. It relies on aligned loads and stores of up to 64 bits being single-copy atomic on both targets, which their comment states. The compiler may still treat a racing plain read as it likes. It boots Linux with virtio on two architectures, so it is a working floor for P09 and not a contract.

On more than one vCPU, INV-0005 records that a worker thread cannot borrow the VM. BloodVM has no borrow to make: each thread gets the VM handle by value and provides its layers again on its own stack, because a thread cannot reach a layer on another thread's frame. The thread creates its own vCPU, runs it and closes it. That last part matches ADR-0003, where one call is the vCPU's whole life.

### What it shows about the phases ahead

**Phase 3, interrupts.** On x86-64 they use the in-kernel interrupt controller: `KVM_SET_TSS_ADDR`, `KVM_CREATE_IRQCHIP` and `KVM_CREATE_PIT2` at VM creation. A device raises a line through a service, `vmm.Irq.raise(line)`, and the layer pulses `KVM_IRQ_LINE` high then low. Every line is treated as edge-triggered. Our `vm_superio.Trigger` is the same seam.

**Phase 3, the loader.** `vmm/x86/kernel.blood` parses an ELF `vmlinux` and a `bzImage` and finds the PVH entry note. It takes a closure `read(at, len)` and returns a list of pieces, each a file offset, a guest address and a length. It touches neither files nor guest memory, so it tests with byte fixtures. Their architecture notes say mapping the kernel file over guest memory made guests boot eight times slower on nested KVM than reading it in.

**Phase 3, feeding a device from another thread.** Devices run on the vCPU thread that touches them, each behind its own lock, and the main thread reaches the same devices through a reference-counted handle. Orders to a vCPU go into a pipe before the kick, so an order is never missed and a stray kick does nothing. `machine.Control` already follows the second rule.

**Phase 4, the queue.** `vmm/virtio/queue.blood` is 251 lines and uses only the `vmm.Ram` service. It reads each guest field once, bounds the chain length by the queue size and reports a broken queue as a value. Its tests run on the byte-buffer layer.

**CI.** Their workflow installs a pinned Blood with upstream's install script, runs the unit tests and then boots KVM guests on a GitHub `ubuntu-24.04` runner after `chmod 666 /dev/kvm`. Our CI runs `just lint` and `just kvm-bindings-check`, and no Blood gate, on the grounds that it has no Blood toolchain.

**Testing by comparison.** Most of their shell suites run the same requests against Firecracker and compare. Our P07 trace against a C reference is the same method at a smaller scale.

**Their notes on Blood.** `docs/blood-notes.md` lists thirteen things the guides do not say, for 0.0.23. Three touch work we have ahead:

- A `@c_fn` is left out of an executable unless something takes its address.
- A dedicated thread cannot reach a layer with state on another thread's frame.
- The compiler cache cannot live inside the checkout.

### Bloodboxer, the wrapped route

Bloodboxer is a Firecracker-compatible monitor for x86-64, first committed on 2026-12-30. Its README calls it Blood "with a C layer for the Linux ABI". It is one flat package of about 6,600 lines of Blood with 94 unit tests, and about 1,300 lines of C in five files that export some 110 `bb_*` functions. It boots Linux with 1 to 8 vCPUs and has virtio block, network, vsock and memory hotplug, and snapshots. Its notes say it was tested on bare-metal Intel and AMD.

It is the closest thing we have to the Wrapper column of INV-0005 built out in full. Each capability we answered in Blood, it answers in C:

| Capability | Bloodboxer | blood-vmm |
| --- | --- | --- |
| C02, `ioctl` shapes | One C function per request. Blood sees integers and byte buffers | Pure, P01 |
| C03, layouts | The kernel headers, with `_Static_assert` on what Blood relies on. Blood reads the CPUID buffer by byte offset | Pure, P02 |
| C04, mappings | `mmap` and `munmap` in C. Blood holds the address as a number | Pure, P03 |
| C05, owners | Linear structures for each descriptor and mapping. No owner borrows another: order comes from nested `defer` | Pure, with borrows that tie a slot to its RAM and a vCPU to its VM |
| C06, exit decoding | C decodes the run page into an 8-byte structure | Pure, P06 and P07 |
| C07 and C08, threads and signals | C: one `pthread` per vCPU blocked in `KVM_RUN`, a `SIGURG` kick, signal masks | Pure for one vCPU |
| C09, shared memory | Guest memory is copied in C. Blood never touches a mapped byte | Unknown |
| C10, event loop | `poll`, `eventfd` and `signalfd` in C | Unknown |

Their notes include a table of each C file, why it stays in C and which decisions are still coupled to the ABI. They also state the cost: the Linux ABI "still receives raw descriptor numbers and addresses", and the static handles in C assume one VM per process.

Four things in it are worth our attention.

**One dispatcher for all devices.** With more than one vCPU, each C worker runs one blocking `KVM_RUN`, publishes its result, sets its bit in a shared eventfd and waits on a semaphore. A single Blood loop reads the eventfd as a bitmap of ready CPUs, serves every exit and hands each run page back. Only that loop changes a device. This is the opposite of BloodVM, where a device runs on the vCPU thread that touched it, behind a lock. The dispatcher needs no lock per device and no Blood code on a vCPU thread. It pays a thread hand-off for every exit: their notes give 149 microseconds for a serial ping at eight vCPUs after batching. It does not remove C09, because the guest still writes a ring while the dispatcher reads it.

**Allocation budgets on tests.** Their queue tests carry `@budget(max_heap_allocs: 0)` and compare `std.perf.heap_allocs()` before and after a request. A request that allocates fails the test. `std.perf.heap_allocs` exists on 0.0.26 and its documentation names the same attribute.

**Ownership tested by mutating the real program.** `tests/check-ownership.sh` copies the sources, deletes or doubles each `defer` that releases an owner, and requires the compiler to answer `linear_not_consumed` or `use_after_move`. Our `tests/refused/` cases and planted defects cover the packages the same way and already check the diagnostic kind. The examples are not covered.

**A test double at the C boundary.** `tests/simulated.c` replaces the device and the requests in a test binary and injects a failure at each acquisition step by an environment variable. `kvm.Host.Fake` and `vmm_sys.Os.Fake` do this for us inside Blood. Their workflow also boots the guest fixture under software emulation, so a runner without `/dev/kvm` still checks the kernel and the initramfs.

Both projects, written apart, put a guest-memory service between the queue code and the host: guest addresses in, a checked copy out, and an in-memory layer for tests. Bloodboxer's is `GuestMemory` in `device_io.blood`.

### What the upgrade to 0.0.28 asks of us

0.0.28 is the newest release. The upgrade notes are written one release at a time, so the move crosses 0.0.27, which carries nearly all of the change.

The 0.0.27 notes count 41 symbols removed, 297 changed and 757 added. Almost all of it is in `tls`, `http`, `grpc`, `mcp` and `bsqlite`, which we do not use. No signature we call in `std.os`, `std.sys`, `std.sync`, `std.ffi` or `std.rt` is in the diff.

The steps `CLAUDE.md` already lists apply unchanged. We have no root `Grant` entry, so the short upgrade path in each `UPGRADE.md` is ours: `blood update`, then `blood rewrite --to 0.0.27 --from 0.0.26` and `blood rewrite --to 0.0.28 --from 0.0.27`, each first without and then with `--apply`. The last one bumps `toolchain:` in the eleven manifests that pin 0.0.26. Whether one `rewrite` can cross two releases is not stated.

Six changes in 0.0.27 could reach our code. Each is a place to look, not a known break:

| Change in 0.0.27 | Where it could reach us | Expected |
| --- | --- | --- |
| `fork` may not use a stateful or cleanup-bearing layer from a `provide` opened inside its enclosing `scope` | Sixteen `fork` sites in `pkg/kvm`, `pkg/machine`, `examples/hello_guest` and spikes P04b, P08, P11, P12 | The ones read take their layers through `needs`, with the `provide` outside the `scope`, so they should pass. `Machine.Up` is stateful, so check every site |
| Outside a root entry, a raw `extern service` in a layer's `needs` must be declared in the enclosing body's own `needs` | `vmm_sys.Os.Live` and `kvm.Host.Live`, which need the private `Raw` services | The examples provide them in `main`. The tests in `vmm_sys_tests.blood` provide `Os.Live` inside test bodies. Whether a test counts as a root entry is not stated |
| Ownership checks reject implicit copies of owned interior-mutable values. Borrows stay allowed | `std.sync.Atomic` and `Mutex` values handed to workers in tests and examples, and `machine.Control` | They are passed as borrows, so they should pass |
| A local started from a literal and then mutated is owned, not static | Any `let text = "..."` that is pushed to later, as the examples build their traces | Compiles or names the line. A borrowed `str` reassigned later needs `.clone()` |
| `blood lint`: `unwired_export` no longer skips `pkg/` by default | Our packages live in `pkg/`. `fake.blood` in `kvm` and `vmm_sys` exports nineteen public items that mostly tests use | Library packages without an entry stay skipped, so this should not fire. If it does, `just blood` fails |
| `std.Vec.filled` needs `T: std.Clone` | Five calls in `machine_tests.blood` | All are `u8`. No change |

The refused cases are the likeliest to move. `tests/run.sh` and the spike runners compare the diagnostic kind, so a case that 0.0.27 rejects for a new reason fails its gate and does not pass by accident. `spikes/p11/refused/machine_in_fork_block.blood` and the two `fork` cases in P04b are the likely ones.

Three runners write a toolchain pin into a generated workspace, where `blood rewrite` will not find it: `tests/run.sh`, `spikes/p12/run.sh` and `spikes/p13/run.sh`.

Two additions are worth using:

- `std.Box` now takes linear values, with `std.Box.into_inner` to get one back. That is a new way to hold a linear owner such as a `Vcpu` in a collection, which the spike for more than one vCPU can try.
- The compiler cache format changed in 0.0.27 and not again in 0.0.28. Our runs pass `--db` with a scratch directory, so nothing is stale.

0.0.28 itself is small: 4 symbols removed, 3 changed and 46 added. The removals are the OpenSSL backends of `crypto` and `tls`, replaced by AWS-LC, and the changes are in `ui`. Three items touch us:

| Change in 0.0.28 | Where it could reach us | Expected |
| --- | --- | --- |
| `std.Unsafe` may sit beside other providers in one `provide` block | Two `provide { std.Unsafe }` blocks in our sources | No change needed. A nested `provide` can be flattened where one exists |
| Typed C pointers in FFI signatures must be the real `std.ffi.Ptr`, `MutPtr` or `CFn` | The `Raw` services in `vmm_sys` and `kvm` | We declare no type of our own with those names, so this should pass |
| `otel.http` and `otel.grpc` send a default `User-Agent` | Nothing today | Matters only once an exporter exists |

### Outcome: upgraded to 0.0.29

Blood 0.0.29 was published on 2026-12-31, after the two sections above were written, and the upgrade went straight to it. A 0.0.29 CLI refuses a pin below 0.0.29, so there is no stop at 0.0.28.

`just check` passes on 0.0.29 with no change to any Blood source file. The package gate ran 150 tests in each profile, its 58 refused cases and its planted defects, and P00 to P08, P04b and P11 to P14 all pass. None of the nine changes listed above needed an edit, and no refused case changed its diagnostic kind. `blood lint` prints the same nine pieces of advice as on 0.0.26 and none of the rules 0.0.29 adds.

`blood rewrite --to 0.0.29 --from 0.0.26` carries 365 migration rules. One matched our code, at five places in `vmm_sys`: `std.ffi.CStr` is now a handle bound to a scope and can no longer be stored or carried in a failure. We pass `c"..."` literals through parameters, which is still allowed.

What 0.0.29 changes that the work ahead should know:

- **`std.ffi.CStr` cannot be stored.** A path built at run time with `CStr.from_str` borrows its arena and cannot leave the `provide` block. An owner that must remember a path keeps a `str`.
- **`pub` and `priv` are rejected on `impl` methods and layer operations,** and `pub impl` is rejected. "Visibility is always written" stops at those two places.
- **`std.BTreeMap` takes linear values,** with `into_values` to get them back. With `std.Box` from 0.0.27 that is two ways to keep linear owners in a collection.
- **`std.Log.Sim` is a new layer,** and `std.log.Record` and `std.log.OwnedField` moved into `std` from the `log` package. A test can provide a layer that records what was logged.
- **`otel.http.LogSink` skips unsampled spans.**
- **`fork` inside a `scope` uses the `Tasks` provider that opened the scope.**
- **New lint rules:** `multi_namespace_file`, `mixed_namespace_dir`, `omitted_default_field`, and `bool_param_flag` now on private functions. None fires on our code today.

Not done: nothing new was written against 0.0.29. P09, P10 and the observability spike are still to run, and the symbols they need were not called.

### Logging, tracing and OpenTelemetry

OpenTelemetry is not in the standard library. Two things exist, and both are in 0.0.26 as well as 0.0.28:

- **`std.Log` is in `std`.** It is a service with a default layer, `std.Log.Null`, that drops everything. It has levelled messages with fields, and spans: `std.Log.span` returns a linear `std.log.Span` that must be ended, and `std.Log.with_span` wraps a body. A span context carries a trace ID and converts to and from a W3C `traceparent`.
- **`otel` is a bundled package**, declared as a dependency with `source: .Blood` and marked early upstream. `otel` holds tracing types and codecs and needs `Clock`, `Env` and `Random`. `otel.http` exports over OTLP/HTTP and provides a `std.Log` sink. It needs `Clock`, `Env`, `Fs`, `Net`, `Process`, `Random`, `Scheduler` and `Stdio`. `otel.grpc` now needs a `tls.Tls` layer in 0.0.27. A bundled `metrics` package for Prometheus counters is pure.

That split fits our package rules. A package states `needs { std.Log }` and writes messages and spans. It gains no capability and no dependency. The program at the root chooses the layer: `std.Log.Null` in tests, a sink from `otel.http` in a monitor. Only that program carries the network capabilities.

BloodVM does not use either. It has its own `vmm/log.blood` and `vmm/metrics.blood`, because it must write Firecracker's log lines and metrics file. Its metrics are a vector of atomics behind one shared handle, added to from the vCPU threads without a lock. We have no such format to match.

What 0.0.27 and 0.0.28 change in `otel`, for whoever adopts it:

- `otel.resource_from_env` merges `OTEL_SERVICE_NAME` and `OTEL_RESOURCE_ATTRIBUTES` over a standard resource. Combine with `resource_from_env().merge(explicit)`.
- `otel.http.Config.timeout` caps the whole export across retries, and `jitter` is on by default.
- `otel.Span` and `otel.SpanData` replace `parent_is_remote` with `parent_locality`.
- From 0.0.28 the exporters send `OTel-OTLP-Exporter-blood/0.0.28` as `User-Agent` unless the caller sets one.
- From 0.0.28 a `tls.Tls` layer backed by AWS-LC replaces the OpenSSL one. Its static archive is downloaded on first build and has no musl target, which matters if a monitor is ever linked statically.

Three things are unknown and decide where spans may go:

- Whether a call to `std.Log` on the vCPU path costs anything under `std.Log.Null`. P08 measured about 23 microseconds from signal to return, so a slow call per exit would show.
- Whether an `otel.http` sink blocks its caller during an export. A vCPU worker must not wait on a network.
- Whether a span, which is linear, can be held across `Machine.run`, where a worker is forked and a layer cannot hold linear state for it.

### What was not checked

- Nothing was built or run. Every statement about BloodVM is from reading its source and documents at one commit.
- Their performance figures were not reproduced.
- The symbols in the table above were looked up on 0.0.26 and not called. Whether `std.sync.fence` or `std.rt.atomic_load_at` can be used from an external package is still P09's question.
- Their thirteen notes were not retried on 0.0.26.
- The arm64, macOS, PCI, snapshot, jailer and seccomp code was not read closely.
- Of Bloodboxer, the snapshot, API, hotplug and autoscaling code was not read, and none of its benchmark figures were reproduced.
- Nothing was compiled with 0.0.27 or 0.0.28. The two tables of changes come from the release notes and a search of our sources. `blood rewrite` without `--apply` would list what it finds, and was not run because it needs the new toolchain installed.
- No `std.Log` or `otel` call was written or run. The descriptions come from `blood map std.log` on 0.0.26 and from upstream's package table.

<!--docz:findings:end-->

<!--docz:conclusion:start-->
## Conclusion

**Answer:** Yes for leads, no for evidence.

The two projects mark the ends of the choice RFC-0001 left open. BloodVM is nearly pure Blood and gives up layout checks and ties between owners. Bloodboxer keeps linear owners and puts every host call in C. Neither does what blood-vmm sets out to show: the host boundary in Blood, with checked layouts and owners tied in the types. Bloodboxer is also the worked example to cite if a capability does end up Wrapper.

BloodVM gives a tried approach for each of C07 to C10 and for most of Phase 3, on a compiler three releases behind ours. None of it changes a status in INV-0005, because our rule is evidence from our own spikes. It makes P09 and P10 cheaper to write, since each now starts from a shape that is known to boot Linux.

It also confirms two choices by showing the other side. Their word arrays and `Copy` handles are less code, and they carry no check of layout and no tie between owners. Those are the two properties blood-vmm exists to show, so we keep `kvm_bindings` and the linear owners as they are.

The upgrade to 0.0.28 looks small for us. Both releases are mostly about packages we do not depend on, and the nine changes that could reach us are expected to pass. The upgrade should come before P09 and P10, so that their evidence is on the compiler we will keep.

For observability the answer is `std.Log` in the packages and an exporter only in the program. OpenTelemetry stays out of every package under `pkg/`.

<!--docz:conclusion:end-->

<!--docz:recommendation:start-->
## Recommendation

Take up, in this order:

1. **Run P09 with three candidates.** `std.rt.atomic_load_at` again on 0.0.26, then a plain read with `std.sync.fence`, then a C wrapper. Record which the compiler accepts from an external package and which keeps its ordering in the release profile. If only the fence works, the ADR must say what it does not guarantee.
2. **Run P10 on `std.os.EpollSys`.** It covers epoll and eventfd. timerfd needs its own binding or a look at `std.sys.Poll`.
3. **Add a spike for more than one vCPU on dedicated threads.** Use `std.sys.Thread.spawn`, create the vCPU on its own thread, and keep the VM alive with a linear owner of the threads that must be joined before `Vm.close`. This is the experiment INV-0005 says `machine` needs.
4. **Deliver interrupts with the in-kernel controller.** For the Phase 3 task, put `KVM_CREATE_IRQCHIP`, `KVM_CREATE_PIT2` and `KVM_SET_TSS_ADDR` in the x86_64 setup module and a `KVM_IRQ_LINE` pulse behind `vm_superio.Trigger`. [P14](../evidence/p14.md) has since booted the pinned kernel from a C reference with the same controller, and IMPL-0002 lists the nine requests it needed. Add them through the allowlist in `tools/kvm-bindgen/gen.c`.
5. **Give `linux_loader` no dependency on memory.** Have it return pieces to copy, from a reader the caller supplies. This drops the `vm_memory` dependency INV-0005 lists for it and lets it test with fixtures. Read the kernel into RAM and do not map the file.
6. **Put a guest-memory service in front of `virtio_queue`.** Guest addresses in, checked and aligned accesses out, with a byte-buffer layer for tests. The queue then needs C09 only in the live layer of `vm_memory`, and its own status can be Pure before P09 is settled.
7. **Check whether a package can state `caps: []`.** If 0.0.26 enforces it, state it on `vm_device`, `vm_allocator`, `vm_superio` and `kvm_bindings`, so the compiler holds the rule that `tools/depcheck` holds today.
8. **Decide whether CI should run the Blood gates.** A pinned install and a runner with `/dev/kvm` are shown to work. This changes a rule in `CLAUDE.md`, so it wants an ADR.
9. **Retry their three notes above** when the dedicated-thread spike is written, and record what still holds on 0.0.26 in the `blood-vmm` skill.

The upgrade is done, to 0.0.29: see the outcome above. The steps as they were recommended for 0.0.28:

1. **Follow the steps in `CLAUDE.md`,** going straight to 0.0.28. Run each `blood rewrite` step once without `--apply` to read its notes.
2. **Check the changes in the two tables above** when `just check` runs, and record in INV-0005 which ones needed an edit.
3. **Bump the pin in the three runners by hand,** and where a refused case now reports another kind, decide whether the case or its expected kind is wrong before changing either.
4. **Update the Environment table of INV-0005** and run `just blood-skill 0.0.28`. The evidence records keep the version they were run on. A spike that is rerun gets a new line, not a rewritten one.

For observability:

1. **Add a spike for `std.Log` on the vCPU path.** Measure a run loop with and without a span per exit under `std.Log.Null`, and try a span held across `Machine.run`. This answers the three unknowns above and is a new capability row in INV-0005.
2. **If it passes, instrument `machine` first:** a span per session and messages for pause, resume, stop and a failed teardown. Keep per-exit events out until the cost is measured.
3. **Put the exporter in an example, not a package.** `examples/` gets one program that provides an `otel.http` sink. `tools/depcheck` and `tests/allowed-deps.txt` must allow `otel` for that example only, and refuse it for every package under `pkg/`.
4. **Write an ADR before `blood_vmm` takes an exporter.** A monitor with `Net` and `Process` capabilities is a larger thing to trust than one without. The ADR should weigh an exporter in the process against writing to a pipe that another process exports.
5. **Count with atomics, as BloodVM does, if metrics are wanted on the hot path.** The bundled `metrics` package is pure and is the first thing to try.

From Bloodboxer:

1. **Put an allocation budget on the hot paths.** Add `@budget(max_heap_allocs: 0)` tests for exit decoding in `kvm`, bus dispatch in `vm_device` and the serial port's register path, each with a planted defect that allocates. Do the same for `virtio_queue` when it exists.
2. **Record the dispatcher design as an alternative before Phase 4.** The design for devices should compare one dispatcher thread with devices on the vCPU thread behind locks, with their costs, and choose in an ADR. The spike for more than one vCPU can measure the hand-off.
3. **Name Bloodboxer's `smp_linux.h` as the fallback** in any wrapper ADR for C07 to C10. It is a small, working C shape for workers and wakeups, and its table of what stays in C is a model for how such an ADR states its boundary.
4. **Mutate the examples as well as the packages.** Add planted defects that delete or double a release in `examples/hello_guest` and `examples/serial_guest`, checked by diagnostic kind.
5. **Check the Phase 3 guest fixture under software emulation.** The kernel is pinned in `tools/guest-kernel/kernel.lock` and P14 builds the initramfs. Booting the pair under QEMU without KVM would check them in CI, apart from our monitor.

Decide against:

- **Their code.** Both licences would allow reuse. We take the ideas and write our own, decided on 2026-12-31: BloodVM's code has no layout checks and Bloodboxer's host boundary is C, so neither would pass our gates as it stands.
- **Word arrays for KVM structures.** No check against the headers.
- **`Copy` handles for descriptors and mappings.** No tie between a vCPU and its VM.
- **A C layer as the default.** Seven packages are built and Pure with evidence. Bloodboxer's layer passes raw descriptors and addresses and keeps process-wide state, which is what `vmm_sys` exists to avoid.
- **Owners that do not borrow.** Nested `defer` orders the releases in one function. It does not stop a vCPU being moved out and outliving its VM.
- **A signal handler for the kick.** ADR-0002's mask needs no handler, so it needs no C global and no handler-safe code. Revisit only if a fatal-signal path is wanted.

Out of scope for now: PCI, snapshots, the jailer, seccomp, arm64 and macOS. They belong to Phase 6 or to no phase. Since then PCI has its own phase in IMPL-0002 and the rest moved to Phase 7.

<!--docz:recommendation:end-->

<!--docz:references:start-->
## References

[INV-0002](0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0005](0005-classify-each-package-as-pure-blood-or-wrapped.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [ADR-0002](../adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) · [ADR-0003](../adr/0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) · [PKG-03](../evidence/pkg-03.md)

- [BloodVM](https://github.com/Deepam02/bloodvm) at commit `d30edcd`: `docs/architecture.md`, `docs/status.md`, `docs/blood-notes.md`.
- [Bloodboxer](https://github.com/Shelter41/bloodboxer) at commit `814c3ef`: `docs/development.md`, `CONTRIBUTING.md`, `kvm_linux.c`, `smp_linux.h`.
- Blood [0.0.27](https://github.com/anomalyco/blood/releases/tag/v0.0.27) and [0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28): `UPGRADE.md` and `api-diff.txt`.

<!--docz:references:end-->
