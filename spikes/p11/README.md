# P11 • Repeated lifecycle and fault injection

Run `./run.sh`. It needs `blood` 0.0.26 and `jq`. The second half needs
read-write access to `/dev/kvm`. Without it the result is BLOCKED.

This is the first spike that builds a machine the way
[ADR-0001](../../docs/adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md)
decided, with real owners in four packages:

| Package | Stands for | Holds |
| --- | --- | --- |
| `sys` | `vmm_sys` | The owned `Mapping` and its sealed `Span`. A keyed `Os` service |
| `kvm` | `kvm` | `Kvm`, `Vm`, `Vcpu` and `Pin`. A keyed `Host` service. No guest RAM |
| `mem` | `vm_memory` | `Region`: guest RAM with guest addressing. Does not depend on `kvm` |
| `app` | `machine` | A layer that holds the device, the RAM, the VM with its pins, and the vCPU |

Each host service has a real layer over libc and a fake layer. Both report
every descriptor, mapping and slot to `sys.Book`, which also holds the fault
plan. So the same accounting runs with and without KVM.

Without KVM, the tests inject a failure at each of ten points and at each
cleanup step, and check what is left and in what order things were released.

With KVM, `app cycles` runs 1,000 lifecycles in one process after 20 to warm
up. Even cycles run a guest that halts. Odd cycles run a guest that never
halts on a worker thread and stop it, as in P08. It compares descriptor and
mapping counts from `/proc/self` against the baseline. `app failed-removal`
runs one lifecycle whose slot removal fails, in a process of its own.

`refused/` holds one misuse per file. Two controls plant a leak and expect
both halves to see it.
