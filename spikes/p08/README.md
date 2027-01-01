# P08 • Native thread ownership and cancellation

Run `./run.sh`. It needs `blood` 0.0.30, a C compiler, the Linux UAPI headers
and read-write access to `/dev/kvm`. Without KVM it reports BLOCKED.

A forked worker creates a VM and a vCPU, then blocks in `KVM_RUN` on a guest
that never halts (`EB FE`). A controller on another thread stops it.

The stop path uses no signal handler:

1. `SIGUSR1` is blocked in the main thread before any worker starts, so
   every thread inherits the block.
2. The worker calls `KVM_SET_SIGNAL_MASK` with an empty set. The signal is
   then unblocked only inside `KVM_RUN`.
3. The controller sets a stop flag and sends the signal to the worker's
   thread with `tgkill`.
4. `KVM_RUN` returns `EINTR` and leaves the signal pending. The worker
   checks the flag, then takes the pending signal with `sigtimedwait`.

A signal sent before the worker enters is still pending at entry, so the
call returns at once. There is no entry race to guard.

Each run does 1,002 trials, 167 of each kind:

| Kind | Stop is requested |
| --- | --- |
| before | Before the worker enters `KVM_RUN` |
| race | A random short time after the worker is released |
| during | 0.1 to 2 ms after the worker has entered |
| twice | As `during`, with two signals in succession |
| after_io | After a port output exit, before it is completed |
| flag | By setting `immediate_exit` before entry, with no signal |

Every trial records the worker's thread ID at start, after setup, at entry
and at close. `after_io` reads RIP before and after the stop to show the
output completed.

`run.sh` runs both profiles under a 120 second watchdog, then two controls
with one line removed each.
