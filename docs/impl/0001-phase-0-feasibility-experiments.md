---
id: IMPL-0001
title: "Phase 0 feasibility experiments"
status: Draft
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD024 MD025 MD041 -->

# IMPL-0001: Phase 0 feasibility experiments

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Objective](#objective)
- [Scope](#scope)
  - [In Scope](#in-scope)
  - [Out of Scope](#out-of-scope)
- [Implementation Phases](#implementation-phases)
  - [Phase 1: Build and host contracts](#phase-1-build-and-host-contracts)
    - [Tasks](#tasks)
      - [P00 • Toolchain and two-runner baseline](#p00--toolchain-and-two-runner-baseline)
      - [P01 • Direct platform FFI and errno](#p01--direct-platform-ffi-and-errno)
      - [P02 • UAPI layout and generation](#p02--uapi-layout-and-generation)
      - [P03 • Mapping lifetime and address stability](#p03--mapping-lifetime-and-address-stability)
      - [P04 • Descriptor and slot ownership](#p04--descriptor-and-slot-ownership)
    - [Success Criteria](#success-criteria)
  - [Phase 2: Guest and resource lifecycle](#phase-2-guest-and-resource-lifecycle)
    - [Tasks](#tasks-1)
      - [P05 • Live KVM control path](#p05--live-kvm-control-path)
      - [P06 • Exit parser and response lifetime](#p06--exit-parser-and-response-lifetime)
      - [P07 • First real guest](#p07--first-real-guest)
      - [P08 • Native thread ownership and cancellation](#p08--native-thread-ownership-and-cancellation)
      - [P11 • Repeated lifecycle and fault injection](#p11--repeated-lifecycle-and-fault-injection)
    - [Success Criteria](#success-criteria-1)
  - [Phase 3: Independent device prerequisites](#phase-3-independent-device-prerequisites)
    - [Tasks](#tasks-2)
      - [P09 • Shared memory semantics](#p09--shared-memory-semantics)
      - [P10 • Event reactor](#p10--event-reactor)
    - [Success Criteria](#success-criteria-2)
- [File Changes](#file-changes)
- [Testing Plan](#testing-plan)
- [Dependencies](#dependencies)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:objective:start-->
## Objective

**Implements:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md)

Validate the low-level Blood packages with a one-vCPU integration example under [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md). All twelve experiments remain open. See [INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md) · [INV-0003](../investigation/0003-measure-the-linux-x8664-kvm-abi.md) for partial local observations.

<!--docz:objective:end-->

<!--docz:scope:start-->
## Scope

<!--docz:in-scope:start-->
### In Scope

- Use a native Linux x86_64 host. Ordinary jobs need a pinned Blood toolchain, compatible Clang, C headers and build tools. Hardware jobs also need accessible KVM and a working virtualization host. A VM runner needs nested virtualization exposed. Use an isolated process with an external timeout for every real guest.

Create `spikes/pNN/` with a README, exact commands, input fixtures, expected observations and one runner. Run native development and release builds for every Blood case. A simulated host can exercise errors but cannot validate ABI lowering or kernel execution. Use PASS, FAIL or BLOCKED. A mismatch is a failure. Mark dependent work BLOCKED until its prerequisite passes. Save the smallest reproducer and compiler diagnostics before considering upstream changes. Continue independent packages.

Implement reusable operations in Blood packages as they are verified. Keep C fixtures inside verification targets and C reference runners in separate executables. Build the actual packages and examples without those inputs in both modes. Direct FFI to platform libraries is allowed. A result obtained through a project-maintained foreign helper cannot satisfy a gate. Treat flakiness as a failure pending diagnosis.

The proposed repetition counts and timeouts are initial lab acceptance criteria. Record host load and revise thresholds explicitly if measurements justify a change.

| ID | Question | Requires | Host |
| --- | --- | --- | --- |
| P00 | Can we reproduce a native build? | None | Ordinary |
| P01 | Can Blood issue correctly shaped calls? | P00 | Ordinary |
| P02 | Does Blood match the Linux ABI? | P00, P01 for round trip | Ordinary |
| P03 | Can we hold stable writable mappings? | P01 | Ordinary |
| P04 | Can we prevent resource misuse? | P00, P03 for integration | Ordinary |
| P05 | Can we open KVM and create a VM? | P01, P02 request subset | KVM |
| P06 | Can we decode exits safely? | P00, P02 for real layouts | Ordinary |
| P07 | Can a real guest emit a byte and halt? | P02–P06 | KVM |
| P08 | Can we interrupt a busy guest? | P00 for worker, P07 for guest | Both |
| P09 | Can we safely share guest data? | P03 | Ordinary |
| P10 | Can our reactor wake and shut down? | P01, P04 | Ordinary |
| P11 | Can we repeat, fail and recover? | P07, P08 for busy cases | Both |

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->
### Out of Scope

- Linux boot, asynchronous device integration and production isolation.

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Use the prerequisites below to schedule independent work. Check tasks only when evidence is available.

---

<!--docz:phase:start-->
### Phase 1: Build and host contracts

<!--docz:tasks:start-->
#### Tasks

##### P00 • Toolchain and two-runner baseline

- [ ] Record the P00 result and attach evidence.

**Build** a minimal executable, a library imported by it and a native test. Pin the exact Blood release or revision, archive hash, Clang version, target CPU, libc, flags and manifest. Capture `uname -m`, `uname -r`, `clang --version`, `blood --version` and the device permissions if present.

**Exercise** two clean builds, including a clean dependency store. Run tests and executable on the intended CPU. Check a missing dependency and an intentionally failing assertion. Establish a separate KVM job that reports blocked on absent or inaccessible hardware.

**Pass** identical expected output and test counts on both builds, failures visible to CI. Save a minimal workspace and environment report. If toolchain availability varies, freeze a known-good build image and rerun. Do not confuse CPU instruction incompatibility with a KVM error.

##### P01 • Direct platform FFI and errno

- [ ] Record the P01 result and attach evidence.

**Build** a tiny C fixture with no-argument, machine-word, const-struct and mutable-struct operations. Return zero, a positive value, and minus one with a chosen errno. Add canaries around writable buffers. Compare direct Blood calls to libc ioctl with an independent C reference.

**Exercise** a 64-bit value above 32 bits, a read/write buffer, an output-only buffer, a failed ioctl on an invalid fd and a non-ioctl fd. Verify C receives the intended value or pointer. Test that a Blood package without the necessary symbol grant fails to build.

**Pass** exact values, unchanged guards and correct errno in both modes. Capture generated declarations and one native trace. On mismatch, isolate the failing argument shape and stop live calls using it.

##### P02 • UAPI layout and generation

- [ ] Record the P02 result and attach evidence.

**Build** the [C probe](../investigation/0003-measure-the-linux-x8664-kvm-abi.md), a matching Blood reporter, and a strict comparator. Cover memory slots, general and special registers, the run header, I/O and MMIO union arms, `immediate_exit`, direction constants and all used requests including any architecture setup requests.

**Exercise** populate distinct fields in C and inspect them in Blood, then reverse direction. Verify padding is initialized before calls. Run the generator twice. Deliberately perturb one field offset and one request number in test data.

**Pass** zero differences, stable regeneration and both corrupt fixtures rejected. Save headers, manifests, outputs and diff. Block consumers of a union until Blood can represent or access its fields correctly. Never use guessed padding to close a mismatch.

##### P03 • Mapping lifetime and address stability

- [ ] Record the P03 result and attach evidence.

**Build** an owned mapping with explicit access mode, length and release. Test anonymous private writable RAM and a shared writable file-backed mapping via a temporary file sized before access. Read the latter from a second mapping.

**Exercise** touch first and last bytes, move the owner through containers, apply allocator pressure and verify base and contents. Reject zero length, overflow, invalid fd and misaligned file offset. Verify failure detection uses the correct sentinel. Use mapping records filtered to the tested address range.

**Pass** identical address through ownership transfers, coherent shared writes, exactly one unmap and no outstanding test mapping after 1,000 cycles. Save address and cleanup summaries. If a managed buffer moves, use OS mappings exclusively. P07 separately validates the vCPU mapping.

##### P04 • Descriptor and slot ownership

- [ ] Record the P04 result and attach evidence.

**Build** an owned descriptor, borrowed access, a slot lease and a fake host that counts close, unregister and unmap calls. Create compile-fail examples for copy, double consumption and use after release. Where static enforcement fails, provide a private owner with checked transitions.

**Exercise** descriptor zero, duplicate slot ID, overlapping regions, map failure, failed registration, failed deregistration, early return and repeated stop. A failed removal must retain RAM until VM destruction is certain.

**Pass** each acquired resource released once, no borrowed close, no live slot pointing at released RAM. Save compiler diagnostics and the ordered ledger. If callers can evade checks through ordinary public APIs, merge the affected owners before proceeding.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

P00–P04 meet their individual thresholds. Start independent fixtures as soon as their dependencies allow.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 2: Guest and resource lifecycle

<!--docz:tasks:start-->
#### Tasks

##### P05 • Live KVM control path

- [ ] Record the P05 result and attach evidence.

**Build** independent minimal C and Blood probes. Open `/dev/kvm` read/write with close-on-exec, require `KVM_GET_API_VERSION == 12`, query `KVM_CAP_USER_MEMORY`, `KVM_CAP_IMMEDIATE_EXIT` and `KVM_CAP_NR_VCPUS`, obtain run mapping length and issue `KVM_CREATE_VM` with machine type zero.

**Exercise** compare on the same host. Check a bad path, simulated access denial, a non-KVM fd and synthetic wrong API version. Compare capability values without converting counts to booleans. Verify close-on-exec and successful cleanup.

**Pass** matching API, capabilities and length, distinct valid VM handle and correct negative classifications. Record C and Blood transcripts, ignoring raw fd number differences. If C fails too, classify host readiness separately.

##### P06 • Exit parser and response lifetime

- [ ] Record the P06 result and attach evidence.

**Build** byte fixtures for port output, repeated port input, MMIO read/write, halt, shutdown, fail-entry and unknown reason. Accept a bounded view and produce owned event data or one pending reply token.

**Exercise** truncate each fixture at field boundaries. Try invalid widths, counts beyond mapping capacity, offsets near the integer maximum, MMIO length nine, wrong-sized replies, duplicate replies and a stale token after another run. Simulate an interrupted syscall with old exit bytes.

**Pass** exact expected payloads for valid cases, deterministic errors for malformed cases, no panic or out-of-range access. Retain a minimized failure corpus and test seeds. Start using synthetic normalized events before P02, then bind fixtures to verified offsets.

##### P07 • First real guest

- [ ] Record the P07 result and attach evidence.

**Build** an independent C reference and a Blood integration example using the public host, KVM and memory packages using one vCPU, no in-kernel interrupt controller, and a zeroed 64 KiB region at guest physical zero. Check architecture requirements, including the Intel TSS reservation where applicable. Reserve the required three pages outside RAM using the supported setup ioctl. Follow the same host configuration in both runners.

- [ ] Create the VM, configure required architecture state, register slot zero and create vCPU zero.
- [ ] Map the shared run area using the kernel-reported length. Read special registers, preserve reset state except for CS base and selector set to zero. Verify real mode. Set RIP to `0x1000` and RFLAGS to `0x2`.
- [ ] Before entry, place `B0 42 E6 E9 F4` at guest address `0x1000`. This loads AL with `0x42`, outputs it to immediate port `0xe9` and halts.
- [ ] Require an output exit on port `0xe9`, width one, count one and byte `0x42`. Re-enter to complete the operation and require `KVM_EXIT_HLT`. No serial device is needed.
- [ ] Tear down using the runtime protocol. Bound each process to five seconds and fail unexpected exits. Compare normalized C and Blood traces.

**Pass** 100 consecutive correct transcripts per mode, no outstanding resources. Change the expected byte to prove the harness detects a mismatch. Save the payload, host capabilities and trace. Diagnose the C reference first if both fail.

##### P08 • Native thread ownership and cancellation

- [ ] Record the P08 result and attach evidence.

**Build** a worker that records the Linux thread ID at creation, setup, entry and close. First block on a host primitive and prove a controller still makes progress. Then replace the P07 payload with a tight self-loop (`EB FE`). Keep a separate watchdog process.

**Exercise** request stop before entry, around the entry race, during execution and twice in succession. Use a targeted signal and a reviewed signal-safe path, checking immediate-exit capability. Also stop after an I/O exit and verify completion before reporting consistent state. A flag written to a running guest alone is insufficient.

**Pass** 1,000 randomized trials per mode, stable owner ID, no watchdog kills, no lost requests and join within a proposed two seconds per trial. Report p50, p99 and max latency. If thread identity or signal safety cannot be established in Blood, block managed execution. Keep synchronous tests under an external watchdog.

##### P11 • Repeated lifecycle and fault injection

- [ ] Record the P11 result and attach evidence.

**Build** a table of failure points after open, create VM, allocate, install slot, create vCPU, map, configure, run and dispatch. Inject each failure independently in the fake host. Repeat real guests in one long-lived process so process exit cannot conceal leaks.

**Exercise** compare warmed-up fd and mapping baselines over 1,000 complete cycles, alternating normal and controlled-stop cases once P08 passes. Track worker count, first failure and cleanup failures separately. Repeat a failed cleanup with retained backing memory inside a disposable subprocess.

**Pass** no unexplained live resources or growth trend, all injected failures correctly classified and no hang. Save ledger, baseline deltas and run distribution. A leak blocks promotion of the affected owner.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

Evaluate normal P11 separately before P08. Require mixed P11 for managed execution.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 3: Independent device prerequisites

<!--docz:tasks:start-->
#### Tasks

##### P09 • Shared memory semantics

- [ ] Record the P09 result and attach evidence.

**Build** aligned producer and consumer slots in shared memory. Exchange a sequence, payload and checksum between C and Blood in each direction, with release publication and acquire consumption plus a return acknowledgement before reuse. Separately inspect optimized loads from externally mutable locations.

**Exercise** one million handoffs per direction with randomized yields, sequence wrap fixtures, bounds checks and deliberate misalignment rejected before atomic access. Inspect optimized IR or assembly for required operations. Verify the public API permits these accesses under Blood's memory model. Do not infer the contract from x86 behavior alone.

**Pass** zero stale payloads, ordering or checksum failures plus documented review of aliasing, access width and compiler ordering. Save listings and counts. If semantics are undocumented, restrict access to stopped guests with no concurrent users. Keep concurrent queues disabled until this gate passes and transport-specific barriers are tested.

##### P10 • Event reactor

- [ ] Record the P10 result and attach evidence.

**Build** a nonblocking eventfd registered with epoll, a wakeable loop, a shutdown event and a timeout source. Probe timerfd separately if useful. No guest is required.

**Exercise** bursts, coalesced counter reads, empty reads, interrupted waits, removal during dispatch, descriptor reuse and shutdown while idle. Associate registrations with generations to discard stale notifications.

**Pass** 10,000 submitted counter increments accounted for, no stale callback or busy spin and clean shutdown within two seconds. Save wakeup counts and resource deltas. Defer asynchronous backends if blocked. Synchronous serial output remains viable.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

Report each result separately. Neither experiment blocks the first guest.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->
## File Changes

| File | Action | Description |
| --- | --- | --- |
| `spikes/pNN/` | Create | One runner and README per experiment |
| `docs/evidence/` | Create | Results with inputs and review decisions |

<!--docz:file-changes:end-->

<!--docz:testing:start-->
## Testing Plan

| Decision | Required evidence |
| --- | --- |
| Single-vCPU library | P00–P07 and normal-path P11 |
| Managed worker | Single-vCPU gate plus P08 and full P11 |
| Asynchronous reactor | P10 and ownership tests |
| Concurrent VirtIO | Managed worker, P09, P10 and later queue-specific tests |

Record each result with the following fields.

```yaml
id: P07
status: BLOCKED
revision: pending
host: pending
compiler_and_flags: pending
header_manifest: pending
commands: []
expected: "OUT e9 42 followed by HLT"
observed: "No Blood or KVM run performed"
artifacts: []
platform_symbols: []
reproducer: null
blocked_dependents: []
decision: pending
reviewer: pending
```

Archive the exact failing input before changing an implementation. Re-run dependent experiments after any compiler, ABI, platform FFI or ownership change.

<!--docz:testing:end-->

<!--docz:dependencies:start-->
## Dependencies

Follow the prerequisite table above and the parallel schedule in [IMPL-0002](../impl/0002-delivery-roadmap.md).

<!--docz:dependencies:end-->

<!--docz:references:start-->
## References

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0003](../investigation/0003-measure-the-linux-x8664-kvm-abi.md)

<!--docz:references:end-->
