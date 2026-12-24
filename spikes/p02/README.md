# P02 • UAPI layout

Run `./run.sh`. It needs `blood` 0.0.21 and Linux UAPI headers.

`fixture.c` includes the real `linux/kvm.h`. For each structure it reports
size and alignment, fills every tracked field with a distinct value, and
checks a structure populated elsewhere. `lib.blood` is a hand-authored
`@repr(C)` subset: the memory region, general and special registers, and the
run page with the I/O and MMIO arms of its exit union. The tests compare
sizes, alignments and 26 request numbers, capability IDs and exit reasons,
then round-trip every structure C to Blood and Blood to C.

Corrupt fixtures:

- `rip` and `rflags` swapped in the Blood declaration. Sizes stay equal, so
  only the round trip catches it.
- `KVM_SET_USER_MEMORY_REGION` changed by one.

There is no generator yet, so "run the generator twice" does not apply.
