---
id: ADR-0001
title: "Tie guest RAM to KVM slots with borrowed pins inside a machine layer"
status: Accepted
author: Donald Gifford
created: 2026-12-29
---

<!-- markdownlint-disable-file MD025 MD041 -->

# ADR-0001: Tie guest RAM to KVM slots with borrowed pins inside a machine layer

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Summary](#summary)
- [Context](#context)
- [Decision](#decision)
  - [Supporting Data](#supporting-data)
- [Consequences](#consequences)
  - [Positive](#positive)
  - [Negative](#negative)
  - [Neutral](#neutral)
- [Alternatives Considered](#alternatives-considered)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:summary:start-->
## Summary

Guest RAM stays with the package that maps it. `kvm` exports a pin that borrows that RAM for as long as a slot is registered, and the compiler refuses to release the RAM while the pin exists. The `machine` is a layer that holds the RAM, the VM and the pins for the length of one `provide`.

It replaces the interim choice from P04, where the `kvm` VM owner held the mapping behind each slot.

<!--docz:summary:end-->

<!--docz:context:start-->
## Context

KVM keeps using registered guest RAM until the slot is removed or the VM is destroyed. Freeing the RAM first is a use-after-free in the kernel's view of the guest. rust-vmm marks the registration call unsafe and leaves the lifetime to the caller.

The first plan split the work the way rust-vmm does: `vmm_sys` maps, `vm_memory` owns guest RAM and `kvm` registers slots. It tied a region to a slot with a lease value held by `machine`.

[P04](../evidence/p04.md) tried a lease held apart from its VM. It could be handed to the wrong VM, which leaked its RAM. Privacy in Blood is per package, so `kvm` could not open the slot call to `machine` alone. P04 merged the owners: the VM took the RAM. That left `vm_memory` with no clear way to reach RAM that `kvm` held, since `kvm` cannot depend on `vm_memory`.

[P04b](../evidence/p04b.md) then tested what Blood's borrowing can enforce across packages on 0.0.26.

<!--docz:context:end-->

<!--docz:decision:start-->
## Decision

1. **`vmm_sys` owns the mapping.** A linear `Mapping` holds a sealed `Span` with the address and length. Only `vmm_sys` can build either.
2. **`vm_memory` owns guest RAM.** A region is a mapping plus guest addressing. It lends windows over the span for checked access. It does not depend on `kvm`.
3. **`kvm` exports a pin.** Installing a slot returns a linear `Pin` that borrows the RAM. It names the `vmm_sys` mapping type, so `kvm` does not depend on `vm_memory`. The RAM cannot be moved or released while the pin exists.
4. **Removal can fail without losing safety.** `Pin.remove` borrows the VM and gives the pin back when the kernel refuses. A pin that came back can end only through `Pin.discard`, which needs a proof value that only `Vm.close` produces. So the RAM outlives the VM whenever a removal failed.
5. **`machine` is a layer.** It declares the RAM, then the VM, then the pins. A layer releases its state in reverse order: slots, VM, RAM. Code under the `provide` calls the machine's service and never holds an owner.
6. **Workers borrow a window.** A worker thread cannot borrow a linear value. It can borrow a window over the span, and the compiler keeps the mapping alive until the worker is joined.

### Supporting Data

All from [P04b](../evidence/p04b.md), three packages, Blood 0.0.26, development and release profiles:

| Claim | Evidence |
| --- | --- |
| A pin keeps its RAM alive across packages | Freeing or moving the RAM while a pin exists is refused with `live_view` |
| A failed removal keeps the RAM until the VM is gone | Freeing the RAM before `Vm.close` is refused. The ledger reads `set:0 close:3 discard:0 free:131072` |
| The proof cannot be forged | Building `Closed` in another package is refused with `privacy_violation` |
| A pin cannot be removed after its VM is closed | `use_after_move` |
| A layer can hold RAM, a VM and a pin that borrows both | The ledger reads `set:0 delete:0 close:6 free:327680` after the `provide` ends |
| A struct cannot | `view_escapes` |
| A worker thread can borrow a window | A forked task on `std.tasks.PoolTasks` reads through one. Freeing the mapping meanwhile is refused |
| Slots can be plugged at run time over reserved RAM | Variant E. The ledger reads `set:0 set:1 delete:0 delete:1 close:6 free:327680`. Freeing the RAM while the reservation exists is refused |
| The span cannot be copied out of its mapping | `.to_owned()` is refused with `not_copyable`. Without the seal field it is accepted |

<!--docz:decision:end-->

<!--docz:consequences:start-->
## Consequences

<!-- What becomes easier or more difficult to do because of this change? -->

<!--docz:positive:start-->
### Positive

- `kvm` holds no guest RAM, which matches kvm-ioctls. `vm_memory` works on a host without KVM.
- The lifetime rule rust-vmm leaves to the caller is checked by the compiler.
- Teardown order is fixed by declaration order in one layer. It cannot be written wrong at a call site.
- No wrapper and no new dependency. This is pure Blood.

<!--docz:positive:end-->

<!--docz:negative:start-->
### Negative

- The RAM is fixed for the life of a `provide`. Adding RAM to a `Vec` that pins already borrow is refused, and a list of pins cannot grow inside a layer. Slots can still change at run time inside RAM reserved up front: P04b variant E does this with one reservation type beside `Pin`, the way virtio-mem works. That type is not part of this decision and is built only if hotplug is wanted. Hotplug of RAM that was not reserved needs reference counting and is untested.
- A layer's operations cannot change plain layer state. Mutable machine state has to sit in a `Shared<Mutex<T>>`, as the P04 fake host does.
- The machine cannot be built in one function and returned to another. It exists only inside its `provide`.
- The span's seal is a workaround. It uses an unused atomic field to make a type shareable between threads but not clonable. Blood has no marker for that.
- Callers handle a `Result` that carries a pin on every removal.

<!--docz:negative:end-->

<!--docz:neutral:start-->
### Neutral

- The host service from P04, with its key and its fake layer, is unchanged.
- DESIGN-0001 and DESIGN-0002 describe this ownership as of acceptance.
- P04b used stand-ins: no memory was mapped and no KVM call was made. [P11](../evidence/p11.md) has since built this shape with real owners in four packages and run 1,000 lifecycles on real KVM.
- P11 refined point 5. One linear value holds the VM and its pins, and one function ends them, so a pin whose removal failed can be ended with the proof from that VM's close. A separate `defer` per pin cannot do that.
- A machine layer runs on a worker thread only when its `provide` is inside a function the `fork` calls. Written directly in the `fork` block it is refused.
- [PKG-03](../evidence/pkg-03.md) refined point 5 again, and added a tie this decision did not name. A vCPU borrows its VM, because the kernel keeps a VM and its slots alive while a vCPU descriptor is open, and the proof in point 4 is false until every vCPU is closed. The layer holds the device, the RAM, the VM and its pins. It cannot hold a vCPU, because running one takes a `mut` borrow that a layer's operations cannot take of layer state. It cannot hand one out, because a layer operation cannot return a borrow of layer state. So one machine operation creates a vCPU, runs it and closes it.

<!--docz:neutral:end-->
<!--docz:consequences:end-->

<!--docz:alternatives:start-->
## Alternatives Considered

- **The VM owns the RAM and lends views (P04b variant B).** It works: `vm_memory` wraps a lent view, and the guest cannot change or close while the view is in use. It handles failed removal without a proof value, and regions can be added once no view is live. It puts guest RAM inside `kvm`, and `vm_memory` then depends on a `kvm` type or a shared one. This is the fallback if the layer shape proves too rigid.
- **A slot that borrows both its VM and its RAM (variant A1).** Simpler than a pin, but the VM cannot be closed while a slot exists, so a slot whose removal failed can never end.
- **A lease value held by `machine` (the first plan).** P04 showed it could be released through the wrong VM.
- **Reference counting with `Shared<T>`.** Moves the guarantee from compile time to a runtime count. Not tested here. It remains the likely answer for hotplug of RAM that was not reserved up front.
- **A C or Rust wrapper that owns the mapping and the registration.** Not needed. Nothing here is beyond pure Blood.

<!--docz:alternatives:end-->

<!--docz:references:start-->
## References

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) · [P04](../evidence/p04.md) · [P04b](../evidence/p04b.md) · [Upstream ownership rules](https://github.com/anomalyco/blood/blob/v0.0.26/docs/features/ownership-spec.md)

<!--docz:references:end-->
