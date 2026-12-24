# P04 • Descriptor and slot ownership

Run `./run.sh`. It needs `blood` 0.0.21 and `jq`. It makes no system calls.

`ws/` is a two-package workspace. `owner` holds the owners and a fake host.
`client` is a caller in another package, which is where misuse has to be
impossible.

- `Kvm` and `Vm` are `linear` structs with private fields. The compiler
  requires each to be closed exactly once.
- `Vm` owns its regions. Callers name a slot number.
- `Host` is the service the owners call. `Host.Fake` keeps an ordered ledger
  of every call and can fail the next open, map, registration or removal.
- Every `Host` operation takes a `Key` that only `owner` can build.

The tests cover descriptor zero, a wrong API version, denied access, zero
length, misalignment, a duplicate slot, overlap, map failure, failed
registration, failed removal, early return, removal through the wrong VM,
double removal, repeated stop and 100 lifecycles.

`refused/` holds one misuse per file. `run.sh` appends each to the client
tests and expects the diagnostic listed in the script. One file ends in
`_ACCEPTED`: another package can read a private field in Blood 0.0.21, so a
caller can learn a descriptor number. It cannot use the number through
`owner`.

Two owner bugs are planted to show the ledger catches them: a leak after a
failed registration, and an unmap under a slot that is still live.
