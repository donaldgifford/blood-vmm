# P06 • Exit parser and reply lifetime

Run `./run.sh`. It needs `blood` 0.0.30, a C compiler and the Linux UAPI
headers. It makes no KVM call.

`ws/parser` reads one exit record from a vCPU run page and returns an owned
event. When the guest waits for data it also returns a `Reply`, the one
answer that exit is owed.

- The parser reaches the page only through a `Page` service: a length and
  checked byte access. It never holds an address. Tests provide a page held
  in memory. P07 provides the real run page.
- Every payload is copied. No event points into the page.
- A `Reply` is linear and borrows its session. It must be given exactly
  once, and the next exit cannot be read until it is.
- After an interrupted run the page still holds the previous exit, so the
  parser does not read it.

`fixture.c` lays out exit records with the real `struct kvm_run`. The parser
reads those bytes too, so its offsets are checked against the header.

`refused/` holds one misuse per file. `run.sh` also removes one check at a
time from the parser and expects the tests to fail.

`ws/guest` is P07's program. A Blood workspace cannot include a package
outside its own directory, so the two spikes share this workspace. P07's
runner and C reference are in [`../p07`](../p07/).
