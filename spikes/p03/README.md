# P03 • Mapping lifetime and address stability

Run `./run.sh`. It needs `blood` 0.0.21.

`lib.blood` defines `Mapping`, a linear owner of an `mmap` range with private
fields. It covers the two shapes the VMM needs: private anonymous memory for
guest RAM and a shared view of a descriptor for the vCPU run page. Reads and
writes go through `std.ffi.Ptr` and are bounds-checked first.

The tests touch the first and last bytes, move the owner through a struct, a
function boundary and an `Option` under allocator pressure, map one `memfd`
twice and check the views agree, reject four bad requests by errno, confirm
the failure value is `MAP_FAILED` and not null, and run 1,000 map and unmap
cycles. After each release `msync` must report that the range is gone.

Negative controls:

- A mapping that is never released is refused at compile time with
  `linear_not_consumed`.
- Expecting a released range to stay mapped fails one test.
