# Packages

The Blood packages of blood-vmm. Each is tested by itself. The package map and the allowed dependencies are in [DESIGN-0002](../docs/design/0002-repository-layout-and-package-boundaries.md).

| Package | What it holds | Depends on |
| --- | --- | --- |
| `vmm_sys` | Owned descriptors and mappings over one host service, with a live layer and a fake layer | nothing |
| `kvm_bindings` | The KVM requests, layouts, run page offsets, capability IDs and exit reasons the first guest needs, for x86_64. Generated from the kernel headers by `tools/kvm-bindgen`, and checked again by a separate C oracle | nothing |
| `kvm` | The KVM device, a VM, a slot that borrows its RAM, a vCPU with typed exits and replies, and the stop signal | `vmm_sys`, `kvm_bindings` |
| `vm_memory` | Guest RAM: regions with guest addresses, and a set of them found by binary search. An access may cross adjacent regions | `vmm_sys` |
| `vm_device` | A bus of address ranges that do not overlap, kept in address order and found by binary search, and the service devices answer through | nothing |
| `vm_allocator` | Address ranges and ID numbers that do not collide: first fit, last fit or an exact base, with an alignment. Kept in ordered trees | nothing |
| `vm_superio` | A 16550A serial port and an i8042 reset controller, after rust-vmm's vm-superio. A device raises its line through the `Trigger` service, and the port sends bytes through `Line` | nothing |
| `linux_loader` | What a Linux boot needs before the guest runs, after rust-vmm's linux-loader: a plan of which bytes of an ELF kernel go where, a kernel command line, and the page of boot parameters. It copies nothing: the caller does | nothing |
| `machine` | A machine as a layer: the KVM device, RAM, and a VM with its slots. Runs a vCPU, routes its exits to buses, and stops it from another thread. x86_64 start in a module | `kvm`, `kvm_bindings`, `vm_memory`, `vm_device`, `vmm_sys` |

The workspace is rooted at the repository root in `workspace.blood`. [`examples/hello_guest`](../examples/hello_guest/main.blood) is a guest that uses these packages and nothing private to them.

```sh
blood test --db "$scratch"                  # every package test, from the repository root
blood test --db "$scratch" --skip-tag kvm   # without the tests that need /dev/kvm
just test-pkg                               # the package gate
```

The package gate is `tests/run.sh`. It runs the tests in both profiles, checks dependencies against `tests/allowed-deps.txt`, checks that each misuse case under `tests/refused/` is rejected by the compiler, and checks that each planted defect makes the tests fail. It then builds the example, compares its trace with the P07 C reference and runs its 1,000 machines.

## Writing against these packages

- **Owners are linear.** An `Fd`, a `Mapping`, a `Region`, a `Memory`, a `Kvm`, a `Vm`, a `Pin`, a `Vcpu` and a `Reply` must each be ended on every path. A `?` that would leave one behind does not compile. Handle the failure in `try`, release the value, then fail again.
- **Releasing reports, it does not fail.** `close` and `free` return an error number and consume the owner either way.
- **A slot borrows its RAM.** While a `Pin` lives, the mapping behind it cannot be freed or moved, and a `Memory` cannot gain a region. End the pin first: `Pin.remove`, or `Pin.discard` with the proof `Vm.close` returns when removal failed.
- **A vCPU borrows its VM.** The kernel keeps a VM and its slots alive while a vCPU descriptor is open, so close every vCPU before `Vm.close`. The compiler refuses the other order.
- **A vCPU runs through a `mut` borrow.** `Vcpu.run` returns a step. Take it apart with `Step.split`. When the guest waits for input, the step carries a `Reply` that borrows the vCPU, so the vCPU cannot run or close until `Reply.give` is called.
- **A layer neither holds a vCPU nor hands one out.** Its operations cannot take a `mut` borrow of layer state, and cannot return a value that borrows it. Create, run and close the vCPU inside a function one layer operation calls, as `Machine.run` does.
- **Use `machine` from a function that takes its `Teardown`.** Provide a `vm_device.Devices` layer, then `machine.Machine.Up(ram, teardown)`, then call `Machine.load` and `Machine.run`. Read `Teardown.failed` after the `provide` ends. A layer does not take the counter as a local.
- **Start a vCPU in long mode with `machine.x86_64`.** Copy the bytes of `x86_64.tables(t)` into guest memory, then start with `.Linux64 { entry, boot_params, stack, tables: t }`. `Machine.run` sets the CPUID and the boot registers first. Without `machine`, on a `kvm.Vcpu` of your own: `set_cpuid2(x86_64.boot_cpuid(...))`, `x86_64.set_msrs`, `x86_64.apply`, and `x86_64.set_lint` once the VM has its interrupt controllers.
- **Each vCPU number is served once per machine.** `Machine.run` is the vCPU's whole life: pause and resume it, do not run it again. A second `Machine.run` with the same number fails with `EEXIST`.
- **Steer a session with `machine.Control`,** as ADR-0003 decides. `StopSignal.block` before any thread starts, then `Control.new`, and share it with the worker that calls `Machine.run`. From any thread, `pause` waits until the worker has parked, `resume` lets it go on and `stop` ends the session. `ask_pause` and `has_parked` ask without waiting. `pause` blocks, so let one thread at a time wait in it, and have a worker that gives up before `Machine.run` call `Control.abandon`. Call `Control.release` after the session.
- **Read a kernel into memory and ask `linux_loader.plan` where it goes.** Copy each `Piece` to its guest address and leave the rest of guest memory zero. `examples/load_kernel` prints a plan.
- **Put a `vm_superio.Serial` behind a mutex in your `vm_device.Devices` layer,** and state `needs { vm_superio.Line, vm_superio.Trigger }` on the layer's header. `examples/serial_guest` has the shape. Feed it with `enqueue_raw_bytes`, which returns how many bytes it took.
- **Read an exit's bytes with `kvm.Data.read`.** `Event.IoOut` and `Event.MmioWrite` carry a `kvm.Data`, which holds eight bytes or fewer in place. Build one with `Data.of`.
- **The stop signal follows ADR-0002.** Without `machine`: `Vcpu.accept` on the worker, a stop flag, `StopSignal.send`, and `StopSignal.take` after the worker stops.
- **Tests that need no host** provide `vmm_sys.Ledger.Memory`, `vmm_sys.Os.Fake` and `kvm.Host.Fake`, then ask `vmm_sys.Audit` what is left. Tests that need KVM carry `@tag("kvm")`.
