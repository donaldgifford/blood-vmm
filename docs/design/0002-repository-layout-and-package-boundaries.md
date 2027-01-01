---
id: DESIGN-0002
title: "Repository layout and package boundaries"
status: Draft
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# DESIGN-0002: Repository layout and package boundaries

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Overview](#overview)
- [Goals and Non-Goals](#goals-and-non-goals)
  - [Goals](#goals)
  - [Non-Goals](#non-goals)
- [Background](#background)
- [Detailed Design](#detailed-design)
  - [Layout](#layout)
  - [Package dependencies](#package-dependencies)
  - [Wrappers](#wrappers)
  - [Binding generation](#binding-generation)
- [API / Interface Changes](#api--interface-changes)
- [Data Model](#data-model)
- [Testing Strategy](#testing-strategy)
- [Migration / Rollout Plan](#migration--rollout-plan)
- [Open Questions](#open-questions)
  - [1. Whether package visibility can restrict the slot call to trusted consumers](#1-whether-package-visibility-can-restrict-the-slot-call-to-trusted-consumers)
  - [2. What language the binding generator is written in](#2-what-language-the-binding-generator-is-written-in)
  - [3. Where a wrapper lives and how a Rust wrapper is built](#3-where-a-wrapper-lives-and-how-a-rust-wrapper-is-built)
  - [4. When a package moves to its own repository](#4-when-a-package-moves-to-its-own-repository)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:overview:start-->
## Overview

One workspace holds every package, each with its own tests, API documentation and a consumer example. This design fixes where things live, which package may import which, how KVM bindings are generated and what CI must prove.

Package directory names are provisional. The tree is a target layout. Create directories as working code lands. Validate the actual Blood workspace manifest and package discovery in P00 before committing conventions.

<!--docz:overview:end-->

## Goals and Non-Goals

<!--docz:goals:start-->
### Goals

- Each package builds, tests and is consumed on its own.
- Dependencies point one way and the build rejects a violation.
- Guest memory and device logic are testable on hosts without KVM.
- A consumer builds from checked-in Blood declarations with no generator, no verification code and no matching running kernel.
- Generated bindings are reproducible from a recorded input manifest.
- A wrapper, where one is needed, is confined to one package and visible in review.

<!--docz:goals:end-->

<!--docz:non-goals:start-->
### Non-Goals

- Scaffolding every planned package before its first consumer.
- Splitting packages into separate repositories. RFC-0001 leaves that for later.
- Applications, command-line tools and management APIs.
- Final package names.

<!--docz:non-goals:end-->

<!--docz:background:start-->
## Background

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) maps each rust-vmm crate to a Blood package. [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) reviewed how rust-vmm separates bindings, ioctls and memory.

[INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md) tried a two-member Blood workspace on 0.0.21. Both build profiles worked and a missing dependency failed the check. A call into a package that was not yet declared as a dependency passed the check. The dependency rules below therefore have no demonstrated enforcement yet.

<!--docz:background:end-->

<!--docz:detailed-design:start-->
## Detailed Design

### Layout

```text
blood-vmm/
  README.md
  workspace.blood            one workspace for pkg/ and the test packages
  docs/
    adr/                     accepted decisions, one per wrapper
    evidence/                small reviewed experiment summaries
  pkg/
    vmm_sys/                 owned descriptors, mappings, errno, platform FFI
    kvm_bindings/
      x86_64/                generated types, requests, capability IDs
    kvm/                     system, VM, vCPU, exits, capability policy
    vm_memory/               guest ranges, regions, access rules
    vm_device/               bus and device interface
    machine/                 region plan, worker lifecycle, exit dispatch, teardown
      arch/x86_64/           register and CPU setup
    vm_allocator/            MMIO and IRQ reservations
    linux_loader/            kernel image and boot parameters
    vm_superio/              serial port and bus-facing registers
    event_manager/           reactor, registration, notifications
    virtio_bindings/         device constants and wire structures
    virtio_queue/            descriptor validation, ring operations
    virtio_device/           transport state, feature negotiation
    blood_vmm/               public composition library (blood-vmm)
  examples/
    kvm_version/
    create_vm/
    hello_guest/
    boot_linux/
  tools/
    depcheck/                dependency allowlist check
    bindgen/                 pinned inputs, allowlist and emitter
  spikes/
    p00/                     one runnable directory per experiment
  tests/
    fixtures/                small guest payloads and synthetic exits
    run.sh                   the package gate
    allowed-deps.txt         the dependency table below, for depcheck
    conformance/             ABI and behavior comparisons, with the C oracle
    refused/                 misuse cases the compiler must reject, per package
    integration/             hardware-dependent runs
    stress/                  repeated teardown and concurrency
```

### Package dependencies

| Package | Direct internal dependencies | Review boundary |
| --- | --- | --- |
| vmm_sys | None | Owns host resources and direct platform FFI |
| kvm_bindings | None | Data declarations only, generated output |
| kvm | kvm_bindings, vmm_sys | Holds no guest RAM. A slot is a pin that borrows a `vmm_sys` mapping |
| vm_memory | vmm_sys | No KVM or device dependency |
| vm_device | None | Pure range and dispatch logic |
| machine | kvm, kvm_bindings, vm_memory, vm_device, vmm_sys | A layer that holds the RAM, the VM and the pins. Runs vCPUs and routes exits. Holds architecture setup as a module, which is why it needs the register layouts in `kvm_bindings` |
| vm_allocator, vm_superio | None initially | Pure range and register logic |
| linux_loader | None | Returns a plan of pieces for the caller to copy, so it needs no guest memory. Changed from `vm_memory` when it was built: [PKG-10](../evidence/pkg-10.md) |
| event_manager | vmm_sys | Owns poll registrations and wakeups |
| virtio_bindings | None | Generated Blood declarations |
| virtio_queue | virtio_bindings, vm_memory | Untrusted descriptor checks |
| virtio_device | virtio_queue, virtio_bindings, event_manager, vm_memory | No KVM handles |
| blood_vmm | machine and selected providers | A reference composition of one machine shape behind a public library API. No package requires it |

An example under `examples/` may use any package. No lower-level package imports the composition library. A downstream application such as `blood-firecracker` lives outside this workspace.

**`machine` and `blood_vmm` are optional.** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) requires that a consumer can do from `kvm` and the other packages whatever these two do, because Firecracker and Cloud Hypervisor compose their machines differently. So:

- Architecture setup in `machine` is written as functions that take a `kvm.Vcpu`, and bytes to write where they need guest memory. None of them needs the `Machine` layer. `machine.arch.x86_64.apply` is the pattern.
- A step that only a `Machine` could do is a defect in the package below it.
- One example boots a guest without `machine`, and the gate runs it.

`vm_memory` owns guest RAM and `kvm` borrows it through a pin, as [ADR-0001](../adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) decided. The pin names the `vmm_sys` mapping type, so `kvm` and `vm_memory` do not depend on each other. [P04b](../evidence/p04b.md) has the evidence and DESIGN-0001 has the detail. Never export an unchecked safe-looking operation to preserve a directory boundary.

### Wrappers

Packages are Blood first. [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) tracks which capabilities each package needs and whether Blood provides them. A wrapper exists only after an ADR accepts it.

- Wrapper source lives inside the package that needs it, in a `native/` subdirectory. The location is provisional.
- A wrapper exposes fixed signatures and carries no guest policy.
- Its ADR names the upstream Blood change that removes it and the test that proves it can go.
- C used only to verify Blood against Linux headers is not a wrapper. It lives in `tools/` and `tests/` and is never linked into a package.

### Binding generation

1. Record the kernel source revision, exported UAPI header hashes, target triple, compiler, flags and generator revision. Generate against a clean exported header tree.
2. Begin with a reviewed allowlist of the requests and fields in P02 and P07. Evaluate ioctl macros with the target C compiler. Use verified Blood accessors for opaque layouts. A field Blood cannot represent stays unavailable until an ADR decides how to reach it.
3. Emit deterministic, architecture-specific Blood declarations. Normalize paths, sort declarations stably and omit timestamps. Keep hand-written wrappers separate.
4. Compile a separate C oracle and compare field offsets, sizes, signedness, union overlap and request numbers. A round trip through C catches errors hidden by equal sizes.
5. Commit generated output and input manifest. CI regenerates twice, compares both runs, then checks the committed tree. Runtime capability checks still apply on every host.

A hand-authored subset is acceptable for Phase 0 with exact conformance. Automate before widening coverage. This is done: `pkg/kvm_bindings/x86_64/abi.blood` is generated by `tools/kvm-bindgen`, and `just kvm-bindings-check` runs in the package gate and in CI.

<!--docz:detailed-design:end-->

<!--docz:api-changes:start-->
## API / Interface Changes

No existing interface changes. This design constrains which package may import which. It defines no public API of its own. The KVM, memory and machine contracts are in [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md). Each later package gets its API from its own design.

<!--docz:api-changes:end-->

<!--docz:data-model:start-->
## Data Model

| Artifact | Contents | Location |
| --- | --- | --- |
| Binding input manifest | Kernel revision, header hashes, target triple, compiler, flags, generator revision | Beside the generated declarations, per target |
| C oracle report | Size, alignment, offset and request number, keyed by structure and member path | Beside the manifest |
| Evidence record | Fields defined in IMPL-0001 | `docs/evidence/` |
| Package classification | Capability and package status with ADR links | INV-0005 |

<!--docz:data-model:end-->

<!--docz:testing:start-->
## Testing Strategy

| Lane | Runs | Required evidence |
| --- | --- | --- |
| Ordinary Linux | Every change | Development and optimized tests, simulated failures, range and exit fixtures, dependency checks and clean consumer builds with verification fixtures excluded |
| ABI | Changes to tools, bindings, compiler, FFI declarations or wrappers | Regeneration diff, C comparison and intentional mismatch test |
| KVM | Trusted changes on an isolated Linux runner | API and version probe, guest transcript, busy stop, resource ledger |
| Stress | Scheduled and before release | Repeated start and stop, fault injection, concurrent queue checks when enabled |
| Upgrade | Candidate compiler or UAPI revision | Old and new comparison of all applicable lanes, generated diff, a rerun of every spike and a recheck of every wrapper's removal test |

External contributions can run the ordinary lane. Run reviewed revisions on a disposable KVM worker with access to the device and no deployment credentials. Print skipped hardware tests explicitly. A required hardware job fails on a missing device. Preserve machine-readable summaries and bounded logs. Avoid guest RAM dumps by default.

Since Blood 0.0.26 the compiler refuses a use of a workspace member the manifest does not declare. It does not know which dependencies this design allows. `tools/depcheck/depcheck.sh` does. It reads the real package dependencies from `blood map --deps` and fails on any pair the allowlist lacks. P00 proves both checks reject an undeclared use.

Dependency checks cover three cases:

- An import the allowlist does not permit fails.
- Verification code linked into a package fails.
- Wrapper code with no accepted ADR fails.

Each unsafe operation needs an owner, valid address range, alignment, concurrency rule, release condition and regression test. Document each platform symbol and grant it explicitly.

<!--docz:testing:end-->

<!--docz:rollout:start-->
## Migration / Rollout Plan

1. P00 settles the workspace manifest and discovery conventions.
2. Land the first verified operations in `vmm_sys` and declarations in `kvm_bindings`.
3. Build `kvm` and `vm_memory` against them. Keep the spikes in `spikes/` after their packages pass. They are the upgrade reproducers.
4. Use P07 and normal P11 to validate the assembled packages before advertising single-vCPU support.
5. Add each later package with its first consumer, in the order [IMPL-0002](../impl/0002-delivery-roadmap.md) gives.

Record the pinned compiler, host boundary and memory model as separate ADRs when evidence supports them.

<!--docz:rollout:end-->

<!--docz:open-questions:start-->
## Open Questions

Each question has lettered options. A recommendation is marked where the evidence supports one.

### 1. Whether package visibility can restrict the slot call to trusted consumers

- a. Do not restrict it. A pin borrows the RAM, so the call is safe for any caller, as [ADR-0001](../adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) decides. *(recommendation)*
- b. Wait for a visibility level in Blood that names the packages allowed to call.

### 2. What language the binding generator is written in

**Answered on 2026-12-31: a.** `tools/kvm-bindgen/gen.c` is a C program that is also the allowlist. It stops when a field it declares does not match the headers. [PKG-08](../evidence/pkg-08.md) is its record.

It must evaluate C macros.

- a. A C program built with the host compiler that prints Blood declarations.
- b. Blood, with the macro values taken from a small C helper.
- c. Shell around the C preprocessor.

### 3. Where a wrapper lives and how a Rust wrapper is built

- a. In `native/` inside the package that needs it, built through the package's `ffi` block.
- b. In one top-level directory for all wrappers, built before the Blood workspace.

A Rust wrapper has no build path from a Blood workspace yet under either option.

### 4. When a package moves to its own repository

- a. When something outside this repository depends on it.
- b. At its first stable release.
- c. Never. The packages stay in one repository.

<!--docz:open-questions:end-->

<!--docz:references:start-->
## References

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md) · [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md)

<!--docz:references:end-->
