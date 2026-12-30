---
id: ADR-0002
title: "Stop a running vCPU with a blocked signal and the KVM signal mask"
status: Proposed
author: Donald Gifford
created: 2026-12-30
---

<!-- markdownlint-disable-file MD025 MD041 -->

# ADR-0002: Stop a running vCPU with a blocked signal and the KVM signal mask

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

A vCPU worker is stopped by a signal that no handler ever receives. The signal stays blocked in every thread, and `KVM_SET_SIGNAL_MASK` unblocks it only inside `KVM_RUN`. The call returns `EINTR`, the worker checks a stop flag, and then takes the pending signal.

This is proposed, not accepted. It answers the open question in DESIGN-0001 about which stop path is primary.

<!--docz:summary:end-->

<!--docz:context:start-->
## Context

A guest that does not halt keeps its worker inside `KVM_RUN` indefinitely. Something outside the worker has to make that call return. The [KVM API](https://docs.kernel.org/virt/kvm/api.html) documents two ways.

1. **A handler sets `immediate_exit`.** A signal interrupts `KVM_RUN`. Its handler writes 1 to `immediate_exit` in the run page, so that a signal arriving just before entry still makes the next entry return at once.
2. **The signal mask.** The signal is blocked in the thread. `KVM_SET_SIGNAL_MASK` gives the kernel a second mask that applies only inside `KVM_RUN`. With the signal unblocked there, `KVM_RUN` returns `EINTR` and the signal is still pending when it does.

Three things bear on the choice in Blood.

- A handler runs in signal context. It must not allocate, lock or log. Blood marks such a function with `@c_fn` and `signal_safe: true`.
- The handler in the first path needs the address of the run page. Blood has no mutable globals, so there is nowhere a handler can find it.
- The first path has an entry race to guard. The second does not: a signal sent before entry is pending at entry.

RFC-0001 asks for pure Blood where it is possible. A handler written in C to reach the run page would be a wrapper.

<!--docz:context:end-->

<!--docz:decision:start-->
## Decision

1. **The stop signal is blocked before any thread starts.** The embedding program calls one function for this at startup, so every later thread inherits the block. The signal is never unblocked in user code and no handler is installed for it.
2. **Each vCPU sets the KVM signal mask.** When a vCPU is configured, `KVM_SET_SIGNAL_MASK` is called with a set that leaves the stop signal unblocked. It is then deliverable only inside `KVM_RUN`.
3. **A stop is a flag and a signal, in that order.** The controller sets an atomic stop flag, then sends the signal to the worker's thread with `tgkill`.
4. **The worker decides.** When `KVM_RUN` returns `EINTR` the worker reads the flag. If it is set the worker stops. If not, the wakeup was spurious and the worker enters again.
5. **The worker takes the signal.** After it stops, the worker takes the pending signal with `sigtimedwait` and a zero timeout. It also does this before it publishes its thread ID, so a signal from an earlier run cannot stop a later one.
6. **`immediate_exit` is not part of the stop path.** A worker may still set it on its own run page before entry, on its own thread, with no signal involved.
7. **The signal number is a parameter.** The spikes used `SIGUSR1`. The library takes the number from its caller and does not claim one.

### Supporting Data

From [P08](../evidence/p08.md), 1,002 trials in each of the development and release profiles, and [P11](../evidence/p11.md), 500 stopped lifecycles in one process in each profile. Blood 0.0.26, one Intel host.

| Claim | Evidence |
| --- | --- |
| A busy guest stops every time | P08: 1,002 of 1,002 in each profile. P11: 500 of 500 in each profile |
| A stop requested before entry is not lost | P08 `before`: 167 of 167. `KVM_RUN` returned at once |
| A stop requested around entry is not lost | P08 `race`: 167 of 167 |
| Two signals in succession leave nothing behind | P08 `twice`: one pending signal, taken, none left |
| A pending port output completes before the stop is reported | P08 `after_io`: RIP moved from `0x2002` to `0x2004` across the stop |
| The path is fast | P08: 23 µs at the median and 53 µs at worst from signal to return |
| No handler code runs | None is installed. With the block removed, the signal kills the process |
| The mask is what makes it work | With `KVM_SET_SIGNAL_MASK` removed, the guest cannot be stopped and the watchdog kills the process |
| No spurious wakeup was seen | P08: 0 in 2,004 trials. The flag check stays, because nothing rules one out |

<!--docz:decision:end-->

<!--docz:consequences:start-->
## Consequences

<!-- What becomes easier or more difficult to do because of this change? -->

<!--docz:positive:start-->
### Positive

- No Blood code runs in signal context. Nothing has to be proven safe to allocate, lock or log there.
- There is no entry race. The design no longer has to guard one.
- No wrapper. The whole path is `pthread_sigmask`, one ioctl, `tgkill` and `sigtimedwait` through ordinary FFI declarations.
- A stop cannot be mistaken for another interruption, because the flag decides and the signal only wakes.

<!--docz:positive:end-->

<!--docz:negative:start-->
### Negative

- The embedding program has a startup duty. If a thread exists before the signal is blocked, a stop sent to it kills the process. The library cannot check this for threads it did not start.
- The library takes one signal number away from the program for the whole process.
- The kernel documentation says this path scales worse than the handler path, because the mask is swapped on every entry. P08 measured one vCPU. More than one is untested.
- A stop is asynchronous. The worker may run briefly after the controller asks.

<!--docz:negative:end-->

<!--docz:neutral:start-->
### Neutral

- A watchdog outside the VM process still enforces a deadline, as DESIGN-0001 requires.
- The worker in P08 and P11 is a `fork` on the task pool. This decision does not depend on that, and does not settle whether a vCPU gets a dedicated thread.
- If many vCPUs make the mask swap too costly, the handler path can be revisited. It would need a way for a handler to reach the run page, which today means a C wrapper or an upstream change to Blood.

<!--docz:neutral:end-->
<!--docz:consequences:end-->

<!--docz:alternatives:start-->
## Alternatives Considered

- **A handler that sets `immediate_exit`.** Not tried. A handler needs the run page address and Blood has no mutable globals to hold it. It would also put Blood code in signal context and bring back the entry race. This is the fallback if the mask path proves too slow with many vCPUs.
- **A handler that does nothing.** It interrupts a running guest, but a signal that arrives just before entry is consumed and the guest then runs unstopped. That is the entry race with no guard.
- **`immediate_exit` written from the controller's thread.** The flag is sampled only at entry, so it cannot wake a guest that is already running. It would also give a second thread write access to the run page.
- **A C wrapper that owns the signal handling.** Not needed. Nothing in the chosen path is beyond pure Blood.
- **Closing the vCPU descriptor from another thread.** It does not interrupt `KVM_RUN`, and it breaks single ownership of the descriptor.

<!--docz:alternatives:end-->

<!--docz:references:start-->
## References

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) · [ADR-0001](0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) · [P08](../evidence/p08.md) · [P11](../evidence/p11.md) · [KVM API](https://docs.kernel.org/virt/kvm/api.html)

<!--docz:references:end-->
