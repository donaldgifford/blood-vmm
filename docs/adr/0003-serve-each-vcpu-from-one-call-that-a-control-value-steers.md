---
id: ADR-0003
title: "Serve each vCPU from one call that a control value steers"
status: Accepted
author: Donald Gifford
created: 2026-12-30
---

<!-- markdownlint-disable-file MD025 MD041 -->

# ADR-0003: Serve each vCPU from one call that a control value steers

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

A vCPU is created, served and closed by one call on its worker thread, and it lives for as long as that call. Another thread steers it through a control value: pause, resume and stop. A paused worker blocks until it is woken. The vCPU never leaves the machine and is never recreated.

This replaces the Phase 1 shape, where `Machine.run` ran a vCPU once and a stopped guest could not go on.

<!--docz:summary:end-->

<!--docz:context:start-->
## Context

Phase 2 of [IMPL-0002](../impl/0002-delivery-roadmap.md) adds the worker lifecycle to `machine`. That needs a vCPU that survives being paused. Phase 1 does not have one: KVM keeps a vCPU until its VM is gone, so `Machine.run` cannot create the same vCPU number twice, and it closes the vCPU when it returns.

Three rules limit where a vCPU can live. [PKG-03](../evidence/pkg-03.md) found the first two and [P12](../evidence/p12.md) checked all of them with stand-in types.

- **A vCPU borrows its VM.** The kernel keeps a VM and its slots alive while a vCPU descriptor is open, so the VM must not be closed first. A layer operation cannot return a borrow of layer state, so a machine layer cannot hand a vCPU to its caller.
- **Running a vCPU takes a `mut` borrow.** That is what stops a second run while a reply is owed. A layer's operations cannot take a `mut` borrow of layer state, so a layer cannot keep a vCPU as state and run it.
- **A value that holds a borrow cannot go in a mutex.** It is not `Portable`. So a mutex in the layer cannot supply the `mut` borrow either.

[ADR-0001](0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) made the machine a layer, and [ADR-0002](0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) fixed how a running vCPU is interrupted. Neither says how long a vCPU lives or how it is told to pause.

<!--docz:context:end-->

<!--docz:decision:start-->
## Decision

1. **One call serves a vCPU for its whole life.** A machine operation creates the vCPU, applies its start, runs the session loop and closes the vCPU. The vCPU is a local of the function that operation calls. The thread that makes the call is the vCPU's worker.
2. **The worker owns the machine.** The machine layer is provided on the worker thread, as in Phase 1 and P11. Another thread holds only the control value.
3. **A control value steers the session.** It replaces `StopHandle` and has three requests: pause, resume and stop. It holds no vCPU, descriptor or run page.
4. **A request is one atomic word.** The word holds what is wanted and a count of requests. A request replaces it with a compare-and-exchange, so the worker always reads a matching pair.
5. **A request wakes the worker both ways.** It sends the stop signal of ADR-0002, which reaches a worker in the guest. A resume or a stop also puts a token on a channel, which reaches a parked worker. A pause sends no token.
6. **The worker trusts the word, not the wake.** At the top of every pass it reads the word. For stop it ends the session. For pause it takes any pending stop signal, records the request count it read, and blocks on the channel. Otherwise it enters the guest.
7. **A pause is acknowledged by number.** `pause` returns when the worker has recorded a count at least as high as that request's. It returns early, reporting failure, if the session has ended.
8. **The worker takes the stop signal** after every interrupted run, before it parks, before it publishes its thread ID and after the session ends. One signal can still be on its way when the session ends, and stays pending in the worker thread until the next of those points.
9. **Failures inside the session are values.** The session returns an outcome. It does not let a failure pass a live vCPU.

### Supporting Data

From [P12](../evidence/p12.md), on real KVM with the real `kvm` and `vmm_sys` packages, in the development and release profiles. Blood 0.0.26, one Intel host.

| Claim | Evidence |
| --- | --- |
| A layer cannot hand out a vCPU | `return_vcpu`: `view_escapes` |
| A mutex cannot hold one | `mutex_shared`, `mutex_plain`: `trait_impl`, no `Portable` |
| A paused guest does not run | 200 pauses in one session: no exit and no entry during any pause, in each profile |
| A resumed guest goes on | 200 of 200 resumes were followed by progress, in each profile |
| The signal reaches a guest that never exits | 50 of 50 pauses of a spinning guest acknowledged and resumed, in each profile |
| A stop reaches a parked worker | `parked`, and 25 of the 50 sessions in `lifecycles`, in each profile |
| Sessions leave nothing behind | 50 sessions in one process: no descriptor growth in each profile. No mapping growth on a quiet host |
| At most one signal is late | No session had more than one, and none was left pending |
| The checks can fail | Six planted defects, each caught |

<!--docz:decision:end-->

<!--docz:consequences:start-->
## Consequences

<!-- What becomes easier or more difficult to do because of this change? -->

<!--docz:positive:start-->
### Positive

- A guest can be paused and resumed without recreating its vCPU.
- The vCPU keeps both compile-time guarantees: it cannot outlive its VM, and it cannot run while a reply is owed.
- No new language rule is relied on. The shape uses a local with a `mut` borrow, atomics shared by view, and a channel.
- A parked worker blocks. It does not spin.
- Stop keeps the ADR-0002 path unchanged.

<!--docz:positive:end-->

<!--docz:negative:start-->
### Negative

- **Nothing outside the worker can touch the vCPU.** Reading registers while paused, or injecting an interrupt, has to become a request the worker carries out. P12 did not build that.
- **Guest RAM is also on the worker.** `Machine.load` and `Machine.read` run where the layer is provided. A controller that needs them must do its loading before the session starts, or ask the worker.
- **Two wake mechanisms.** A request that sent only one of them would hang a worker in the other state. Three of P12's planted defects are of that kind.
- **A pending signal can outlive a session** on a pooled worker thread. It is harmless while the signal stays blocked, and the next session on that thread takes it.
- **One session per vCPU number per machine.** The call is the vCPU's life.

<!--docz:negative:end-->

<!--docz:neutral:start-->
### Neutral

- Built in `machine` as `Control`, with [PKG-04](../evidence/pkg-04.md) as the record. The control holds the channel, is released when the session is over, and has a request that does not wait.
- ADR-0001 and ADR-0002 stand. This adds to point 5 of ADR-0001 and builds on ADR-0002.
- `Machine.run` in Phase 1 is the special case of a session that is never paused. Its exit dispatch does not change.
- More than one vCPU is not decided here. A worker thread cannot borrow a linear value such as the VM, so several workers cannot each create a vCPU from one machine as things stand. That needs its own experiment.
- Under load the thread pool added threads during P12's 50-session run, and the mapping count rose by 4. Descriptors did not grow and a quiet host showed no growth. Whether pooled threads are the right home for vCPU workers is open. See the record.

<!--docz:neutral:end-->
<!--docz:consequences:end-->

<!--docz:alternatives:start-->
## Alternatives Considered

- **Keep the vCPU as layer state and make `run` take no `mut` borrow.** P12's `cell_state` case compiles. The vCPU would last across calls and could be reached from any operation. It gives up the compile-time rule that a vCPU cannot run while a reply is owed, and a check at run time would replace it. Rejected while the other shape works, and kept as the fallback if several vCPUs or inspection turn out to need it.
- **Lend the vCPU to the caller's closure.** P12's `closure` case compiles, and the closure cannot keep the vCPU. It lasts as long as the closure, which is the same lifetime as a session with the loop written by the caller. It does not help another thread steer the vCPU, and a service operation cannot be generic over the closure's failure. Not chosen as the main shape. It may suit inspection on the worker thread later.
- **Recreate the vCPU on resume.** KVM refuses a second vCPU with the same number, and a new one would not have the old one's state.
- **Recreate the whole machine.** The guest's state is lost. That is a restart, not a resume.
- **Park by spinning on the word.** No channel is needed, and a core is burned for every paused vCPU.
- **Park in `sigtimedwait` on the stop signal.** One wake mechanism in place of two. It needs a blocking wait in `kvm` that does not exist yet, and P12 did not try it. Worth a look when this is built.

<!--docz:alternatives:end-->

<!--docz:references:start-->
## References

- [P12 evidence](../evidence/p12.md) and `spikes/p12/`
- [PKG-04](../evidence/pkg-04.md): the decision as built in `machine`
- [PKG-03](../evidence/pkg-03.md): a vCPU borrows its VM and runs inside one machine operation
- [ADR-0001](0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) and [ADR-0002](0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md)
- [IMPL-0002](../impl/0002-delivery-roadmap.md), Phase 2

<!--docz:references:end-->
