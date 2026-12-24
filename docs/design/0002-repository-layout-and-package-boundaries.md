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
  - [Binding generation](#binding-generation)
- [API / Interface Changes](#api--interface-changes)
- [Data Model](#data-model)
- [Testing Strategy](#testing-strategy)
- [Migration / Rollout Plan](#migration--rollout-plan)
- [Open Questions](#open-questions)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:overview:start-->
## Overview

Build each package in Blood with its own tests, API documentation and a consumer example. Package directory names below are provisional. Keep generated bindings and typed wrappers under the same review and CI process. Use an example to drive each new public API. The tree is a target layout. Create directories as working code lands. Validate the actual Blood workspace manifest and package discovery in P00 before committing conventions.

<!--docz:overview:end-->

## Goals and Non-Goals

<!--docz:goals:start-->
### Goals

- Test guest memory and devices on hosts without KVM.

<!--docz:goals:end-->

<!--docz:non-goals:start-->
### Non-Goals

- Scaffolding every planned package before its first consumer.

<!--docz:non-goals:end-->

<!--docz:background:start-->
## Background

[INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md) · [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md)

<!--docz:background:end-->

<!--docz:detailed-design:start-->
## Detailed Design

```text
blood-vmm/
  README.md
  docs/
    adr/                     accepted decisions and supersession history
    evidence/                small reviewed experiment summaries
  pkg/
    vmm_sys/                 owned fds, mappings, errno, platform FFI
    kvm_bindings/
      x86_64/                generated types, requests, capability IDs
    kvm/                     system, VM, vCPU, exits, capability policy
    vm_memory/               guest ranges, regions, access rules
    machine/                 slot leases, worker lifecycle, teardown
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
    abi_check/               C oracle and report comparator
    bindgen/                 pinned inputs, allowlist and emitter
  spikes/
    p00/                     one runnable directory per experiment
  tests/
    fixtures/                small guest payloads and synthetic exits
    conformance/             ABI and behavior comparisons
    integration/             hardware-dependent runs
    stress/                  repeated teardown and concurrency
```

### Binding generation

1. Record the kernel source revision, exported UAPI header hashes, target triple, compiler, flags and generator revision. Generate against a clean exported header tree.
2. Begin with a reviewed allowlist of the requests and fields in P02 and P07. Evaluate ioctl macros with the target C compiler. Use verified Blood accessors for opaque layouts. Leave unrepresentable fields unavailable.
3. Emit deterministic, architecture-specific Blood declarations. Normalize paths, sort declarations stably and omit timestamps. Keep hand-written wrappers separate.
4. Compile a separate C oracle and compare field offsets, sizes, signedness, union overlap and request numbers. A round trip through C catches errors hidden by equal sizes.
5. Commit generated output and input manifest. CI regenerates twice, compares both runs, then checks the committed tree. Runtime capability checks still apply on every host.

A hand-authored subset is acceptable for Phase 0 with exact conformance. Automate before widening coverage. Release consumers should not need a generator or a matching running kernel to compile.

<!--docz:detailed-design:end-->

<!--docz:api-changes:start-->
## API / Interface Changes

| Package | Direct internal dependencies | Review boundary |
| --- | --- | --- |
| vmm_sys | None | Owns host resources and direct platform FFI |
| kvm_bindings | None | Data declarations only, generated output |
| kvm | kvm_bindings, vmm_sys | Raw slot operations internal to the trusted composition boundary |
| vm_memory | vmm_sys | No KVM or device dependency |
| machine | kvm, vm_memory, vmm_sys | Retains backing memory and joins workers |
| vm_allocator, vm_superio | None initially | Pure range and register logic |
| linux_loader | vm_memory | Writes through bounded initialization access |
| event_manager | vmm_sys | Owns poll registrations and wakeups |
| virtio_queue | virtio_bindings, vm_memory | Untrusted descriptor checks |
| virtio_device | virtio_queue, virtio_bindings, event_manager, vm_memory | No KVM handles |
| virtio_bindings | None | Generated Blood declarations |
| blood_vmm | machine and selected providers | Composes a VM behind a public library API |

A downstream application such as `blood-firecracker` consumes `blood-vmm`. Keep CLI, process policy and management APIs outside this workspace. No lower-level package imports the composition library.

If a package cannot expose a slot call only to trusted consumers, keep that call and its lease owner together in the KVM package until the language supports a clean split. Avoid exporting an unchecked safe-looking operation to preserve a directory boundary.

<!--docz:api-changes:end-->

<!--docz:data-model:start-->
## Data Model

Keep the generated declarations, input manifest and C report together by target. Identify fields by structure and member path.

<!--docz:data-model:end-->

<!--docz:testing:start-->
## Testing Strategy

| Lane | Runs | Required evidence |
| --- | --- | --- |
| Ordinary Linux | Every change | Native debug and optimized tests, simulated failures, range and exit fixtures, dependency checks and clean consumer builds with verification fixtures excluded |
| ABI | Changes to tools, bindings, compiler or FFI declarations | Regeneration diff, C comparison and intentional mismatch test |
| KVM | Trusted changes on isolated Linux runner | API/version probe, guest transcript, busy stop, resource ledger |
| Stress | Scheduled and before release | Repeated start/stop, fault injection, concurrent queue checks when enabled |
| Upgrade | Candidate compiler or UAPI revision | Old/new comparison of all applicable lanes, generated diff and explanation |

External contributions can run the ordinary lane. Run reviewed revisions on a disposable KVM worker with access to the device and no deployment credentials. Print skipped hardware tests explicitly. A required hardware job fails on a missing device. Preserve machine-readable summaries and bounded logs. Avoid guest RAM dumps by default.

Each unsafe operation needs an owner, valid address range, alignment, concurrency rule, release condition and regression test. Document each platform symbol and grant it explicitly. Check package manifests and link inputs for foreign sources, prebuilt helpers and verification dependencies. Test that a forbidden dependency fails the check. Record the pinned compiler, host boundary and memory model as separate ADRs when evidence supports them.

<!--docz:testing:end-->

<!--docz:rollout:start-->
## Migration / Rollout Plan

After P00, land the first verified operations in `vmm_sys` and declarations in `kvm_bindings`. Build `kvm` and `vm_memory` against them. Keep experimental harnesses in spikes. Use P07 and normal P11 to validate the assembled packages before advertising single-vCPU support.

<!--docz:rollout:end-->

<!--docz:open-questions:start-->
## Open Questions

Can package visibility enforce the trusted slot boundary? Can a clean consumer build each package using only its declared dependencies?

<!--docz:open-questions:end-->

<!--docz:references:start-->
## References

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md)

<!--docz:references:end-->
