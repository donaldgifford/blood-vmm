# Packages

The Blood packages of blood-vmm. Each is tested by itself. The package map and the allowed dependencies are in [DESIGN-0002](../docs/design/0002-repository-layout-and-package-boundaries.md).

| Package | What it holds | Depends on |
| --- | --- | --- |
| `vmm_sys` | Owned descriptors and mappings over one host service, with a live layer and a fake layer | nothing |
| `kvm_bindings` | The KVM requests, layouts, run page offsets, capability IDs and exit reasons the first guest needs, for x86_64. Hand-written, checked against the kernel headers | nothing |
| `kvm` | The KVM device, a VM, a slot that borrows its RAM, a vCPU with typed exits and replies, and the stop signal | `vmm_sys`, `kvm_bindings` |
| `vm_memory` | Guest RAM: regions with guest addresses, and a fixed set of them | `vmm_sys` |

The workspace is rooted at the repository root in `workspace.blood`.

```sh
blood test --db "$scratch"                  # every package test, from the repository root
blood test --db "$scratch" --skip-tag kvm   # without the tests that need /dev/kvm
just test-pkg                               # the package gate
```

The package gate is `tests/run.sh`. It runs the tests in both profiles, checks dependencies against `tests/allowed-deps.txt`, checks that each misuse case under `tests/refused/` is rejected by the compiler, and checks that each planted defect makes the tests fail.

## Writing against these packages

- **Owners are linear.** An `Fd`, a `Mapping`, a `Region`, a `Memory`, a `Kvm`, a `Vm`, a `Pin`, a `Vcpu` and a `Reply` must each be ended on every path. A `?` that would leave one behind does not compile. Handle the failure in `try`, release the value, then fail again.
- **Releasing reports, it does not fail.** `close` and `free` return an error number and consume the owner either way.
- **A slot borrows its RAM.** While a `Pin` lives, the mapping behind it cannot be freed or moved, and a `Memory` cannot gain a region. End the pin first: `Pin.remove`, or `Pin.discard` with the proof `Vm.close` returns when removal failed.
- **A vCPU runs through a `mut` borrow.** `Vcpu.run` returns a step. Take it apart with `Step.split`. When the guest waits for input, the step carries a `Reply` that borrows the vCPU, so the vCPU cannot run or close until `Reply.give` is called.
- **A machine layer cannot hold the vCPU it runs.** A layer's operations cannot take a `mut` borrow of layer state. Keep the vCPU as a local of the function that runs it, as the tests in `pkg/kvm` do.
- **The stop signal follows ADR-0002.** `StopSignal.block` before any thread starts, `Vcpu.accept` on the worker, a stop flag, then `StopSignal.send`. The worker calls `StopSignal.take` after it stops.
- **Tests that need no host** provide `vmm_sys.Ledger.Memory`, `vmm_sys.Os.Fake` and `kvm.Host.Fake`, then ask `vmm_sys.Audit` what is left. Tests that need KVM carry `@tag("kvm")`.
