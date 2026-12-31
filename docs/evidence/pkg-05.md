# PKG-05 • `vm_allocator`

Recorded 2026-12-30. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record: it covers the `vm_allocator` task of Phase 2 in [IMPL-0002](../impl/0002-delivery-roadmap.md).

```yaml
id: PKG-05
status: PASS
revision: af494b2
host: Linux 6.18.68 x86_64, Intel VT-x with unrestricted guest, 16 CPUs, /dev/kvm read-write
compiler_and_flags: blood 0.0.26 (9278c48e, store vintage 33f2e756), development and release profiles
header_manifest: null
commands: ["tests/run.sh"]
expected: "The package passes its tests alone in both profiles, needs nothing from the host, and an example that uses only public packages lays out a board with it"
observed: "117 of 117 tests passed in both profiles, 16 of them for vm_allocator. 46 misuse cases were rejected with the expected diagnostic and no other, and 6 correct-use controls were accepted. 67 of 67 planted defects failed at least one test, 16 of them in vm_allocator. The example printed the expected plan in both profiles. A pool of 20,000 ranges was filled, half freed and refilled in 10 ms"
artifacts: ["pkg/vm_allocator/", "examples/board_plan/", "tests/refused/vm_allocator/", "tests/run.sh"]
platform_symbols: []
capabilities: []
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "vm_allocator is Pure. It has no dependency and no FFI, and is built on the ordered trees in Blood's std"
reviewer: pending
```

## What was built

- **`Addresses`** is a pool of addresses and the ranges held from it. `allocate(len, align, policy)` returns a `Range`, and `free` takes one back exactly as it was returned.
- **`Policy`** is `First` for the lowest base that fits, `Last` for the highest, and `Exact { base }` for one base and no other.
- **`Ids`** is a pool of ID numbers such as interrupt lines. `allocate` returns the lowest free one.
- **`Refused { why }`** is the one failure, with seven reasons: empty, wraps, align, outside, overlaps, no room and not held.
- **A refused request changes nothing.**
- The package has no dependency, no `ffi` block and no service.

## The structure

rust-vmm's vm-allocator keeps free and allocated ranges as nodes of one AVL interval tree. This package keeps the same two kinds of range in the ordered trees of Blood's std.

| Tree | Key to value | Used for |
| --- | --- | --- |
| `held`, a `std.BTreeMap` | Base to length | Checking and removing a freed range, and listing what is held |
| `up`, a `std.BTreeMap` | A gap's last address to its base | Finding the gap that contains an address, and first fit |
| `down`, a `std.BTreeMap` | `MAX` minus a gap's last address, to its base | Last fit |
| `freed` in `Ids`, a `std.BTreeSet` | A freed ID | The lowest freed ID |

- **Every address in the pool is in one held range or one free gap,** and no two gaps touch. A test helper checks this, and that `up` and `down` hold the same gaps, after every step of the mixed test.
- **The gap that contains an address** is the first gap whose last address is at or above it, if that gap also starts at or below it. That is one range walk that stops at its first entry.
- **An allocation splits one gap** into what is left below the range and what is left above.
- **A free joins the new gap** to a gap that ends just below it and to one that starts just above.
- **There are two gap trees because `std.BTreeMap` walks upward only.** A last fit has to start from the top, so `down` holds the same gaps under a reversed key.

| Operation | Cost in a pool of n ranges |
| --- | --- |
| Exact request | A few tree lookups: O(log n) |
| Free | A few tree lookups: O(log n) |
| First or last fit | O(log n) for each gap looked at, stopping at the first that fits |
| Allocate or free an ID | O(log n) |

A first or last fit can still look at every gap when none of the early ones fits. vm-allocator's `first_match` and `last_match` walk its nodes the same way: its tree stores a height in each node and nothing that would let a search skip a subtree. That is a reading of its source on 2026-12-30, not a measurement.

## Measured

[P13](p13.md) built two other structures beside this one and gave all three the same work: the sorted vector that was the first version of this package, and an AVL tree of free and held ranges as vm-allocator has it. All three gave the same answer at every step of 20,000 mixed requests.

| Work, release profile | Vector | This package | AVL tree |
| --- | --- | --- | --- |
| One pool, 20,000 ranges: fill, free every other, refill | 2,369 ms | 10 ms | 870 ms |
| 20,000 pools of 30 ranges each | 61 ms | 137 ms | 168 ms |

The package stays on the ordered trees. The vector is faster for a small pool by about 4 microseconds a pool, and far slower for a large one.

## Where it differs from vm-allocator

| vm-allocator | Here | Why |
| --- | --- | --- |
| One AVL tree written for the crate, with free and allocated nodes | Three trees from std | P13 built both. The AVL tree walks held nodes on a first or last fit and took 80 times as long to fill a pool of 20,000 ranges |
| `free` succeeds on a range that is in the tree as a free node | `free` refuses any range that is not held, or is part of one | A caller that frees the wrong thing should hear about it |
| A pool is a base and a size | The same, so a pool cannot cover all 2^64 addresses | A length of 2^64 does not fit in the type. A pool may still end at the last address |
| A separate error for each reason, twelve in all | One `Refused` with seven reasons | The reasons a caller acts on |

Three behaviours of vm-allocator that showed up while reading its source were not carried over. They were read, not run, so they may be wrong: a free neighbour one address long is not merged, an exact request for the last address of a free node is refused, and a free at address 1 can fail after the node is removed. The tests here cover each case: one-address ranges, an exact request at the last address of the pool, and pools that start at zero.

## Tests

Sixteen, with no host and no fake.

| Area | What the tests show |
| --- | --- |
| Pool bounds | A pool needs a length, may end at the last address there is, and may not wrap |
| First fit | Lowest aligned base, and a hole is used by a request that fits it |
| Last fit | Highest aligned base, packing downward |
| Exact | Held where asked. Refused when unaligned, outside, wrapping or overlapping on either side. Adjacent ranges are accepted |
| Refusals | A refused request leaves the held ranges as they were |
| Free | A freed range can be held again. Part of a range, a span of two, and a freed range are refused |
| Edges | A pool ending at 2^64 - 1 and one starting at 0 are filled completely with no overflow trap |
| Joining | Freed neighbours become one gap, whichever is freed last, and the whole pool can be held again as one range |
| Mixed | 400 requests of mixed policy, length and alignment with frees between them. After every one, the held ranges and the gaps cover the pool exactly once |
| Scale | 20,000 ranges held from both ends, every other one freed so that no gaps join, a request for two pages refused, and all of them held again by exact address |
| IDs | Lowest first, run out at the last, reuse lowest first, refuse a free of an ID that is not held, and work at the highest ID. 100,000 IDs held, half freed and held again in order |

Blood traps on integer overflow, so the edge tests would stop on a sum that wraps, not pass with a wrong answer.

## Planted defects

| Defect | Tests that fail |
| --- | --- |
| An alignment of three is accepted | 1 |
| An exact request may end in the next range | 2 |
| An exact request may run past the pool | 1 |
| A held address is taken for the gap above it | 3 |
| First fit ignores the length | 5 |
| First fit does not align | 4 |
| Last fit may start below the gap | 3 |
| The gap below a new range is lost | 7 |
| The gap above a new range starts inside it | 9 |
| Part of a range can be freed | 1 |
| A freed range does not join the gap below | 3 |
| A freed range does not join the gap above | 2 |
| A used gap stays in the falling tree | 10 |
| IDs run past the last | 3 |
| A freed ID comes back highest first | 2 |
| An ID can be freed twice | 1 |

## Misuse cases

| Case | Diagnostic |
| --- | --- |
| Building an address pool by hand | `privacy_violation` |
| Building an ID pool by hand | `privacy_violation` |
| Reading a pool's last address | `sealed_field_read` |
| Winding the ID counter back | `sealed_field_write` |
| Calling a fitting helper that does not look at what is held | `unbound_name` |

## The example

`examples/board_plan` places three devices in a 64 KiB window with one interrupt line each, puts each on a `vm_device` bus, and prints the plan. A fourth device finds no line left and gives its window back. A fifth asks for an address that is taken. The gate compares the output with `examples/board_plan/expected.txt` in both profiles. No guest runs.

## Not covered

- **Nothing in `machine` uses the package yet.** The example joins it to a bus by hand.
- **The worst case of a first or last fit**, where many gaps are too small, was not timed. The scale test checks that such a request is refused correctly.
- **Many pools at once.** One pool was timed. Thousands of machines with a pool each were not.
- **Whether a walk that stops early costs O(log n).** It stops by failing from the closure, and the cost of that was not measured apart from the totals above.
- **vm-allocator itself was not run.** P13 built its design a second time in Blood. The comparison says how that design behaves here, not how fast the Rust crate is.
- **Use from two threads.** A pool is a plain value with no lock.
- **The mixed test uses one fixed seed.**
- **One compiler.**
