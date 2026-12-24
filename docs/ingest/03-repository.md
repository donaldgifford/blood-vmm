# Repository design • One workspace, independently testable packages

[Index](../README.md) · [Build order](05-roadmap.md)

Keep generated bindings and typed wrappers under the same review and CI process. Use an example to drive each new public API. The tree is a target layout. Create directories as working code lands. Validate the actual Blood workspace manifest and package discovery in P00 before committing conventions.

```text
blood-vmm/
  README.md
  docs/
    adr/                     accepted decisions and supersession history
    evidence/                small reviewed experiment summaries
  pkg/
    vmm_sys/                 owned fds, mappings, errno, Linux adapter
      native/                fixed-signature C helpers when justified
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
  examples/
    kvm_version/
    create_vm/
    hello_guest/
    boot_linux/
  apps/
    microvm/                 CLI composition and exit codes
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

## Allowed dependency direction

| Package | Direct internal dependencies | Review boundary |
| --- | --- | --- |
| vmm_sys | None | Owns native resources and private C adapter |
| kvm_bindings | None | Data declarations only, generated output |
| kvm | kvm_bindings, vmm_sys | Raw slot operations internal to the trusted composition boundary |
| vm_memory | vmm_sys | No KVM or device dependency |
| machine | kvm, vm_memory, vmm_sys | Retains backing memory and joins workers |
| vm_allocator, vm_superio | None initially | Pure range and register logic |
| linux_loader | vm_memory | Writes through bounded initialization access |
| event_manager | vmm_sys | Owns poll registrations and wakeups |
| virtio_queue | virtio_bindings, vm_memory | Untrusted descriptor checks |
| virtio_device | virtio_queue, virtio_bindings, event_manager, vm_memory | No KVM handles |
| microvm | machine and selected providers | Installs routing and startup policy |

If a package cannot expose a slot call only to trusted consumers, keep that call and its lease owner together in the KVM package until the language supports a clean split. Avoid exporting an unchecked safe-looking operation to preserve a directory boundary.

## Binding generation

1. Record the kernel source revision, exported UAPI header hashes, target triple, compiler, flags and generator revision. Generate against a clean exported header tree.
2. Begin with a reviewed allowlist of the requests and fields in P02 and P07. Evaluate ioctl macros with the target C compiler. Keep unsupported unions, bitfields and flexible tails opaque behind typed accessors.
3. Emit deterministic, architecture-specific Blood declarations. Normalize paths, sort declarations stably and omit timestamps. Keep hand-written wrappers separate.
4. Compile a separate C oracle and compare field offsets, sizes, signedness, union overlap and request numbers. A round trip through C catches errors hidden by equal sizes.
5. Commit generated output and input manifest. CI regenerates twice, compares both runs, then checks the committed tree. Runtime capability checks still apply on every host.

A hand-authored subset is acceptable for Phase 0 with exact conformance. Automate before widening coverage. Release consumers should not need a generator or a matching running kernel to compile.

## CI and review

| Lane | Runs | Required evidence |
| --- | --- | --- |
| Ordinary Linux | Every change | Native debug and optimized tests, simulated failures, range and exit fixtures, dependency checks |
| ABI | Changes to tools, bindings, compiler or native code | Regeneration diff, C comparison and intentional mismatch test |
| KVM | Trusted changes on isolated Linux runner | API/version probe, guest transcript, busy stop, resource ledger |
| Stress | Scheduled and before release | Repeated start/stop, fault injection, concurrent queue checks when enabled |
| Upgrade | Candidate compiler or UAPI revision | Old/new comparison of all applicable lanes, generated diff and explanation |

External contributions can run the ordinary lane. Run reviewed revisions on a disposable KVM worker with access to the device and no deployment credentials. Print skipped hardware tests explicitly. A required hardware job fails on a missing device. Preserve machine-readable summaries and bounded logs. Avoid guest RAM dumps by default.

Each unsafe operation needs an owner, valid address range, alignment, concurrency rule, release condition and regression test. Each native symbol needs a reason, exact FFI grant and removal criterion. Keep C adapters free of guest policy. Record the pinned compiler, host boundary and memory model as separate ADRs when evidence supports them.
