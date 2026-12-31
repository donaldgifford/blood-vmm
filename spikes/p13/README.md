# P13: three structures for the address allocator

`vm_allocator` hands out address ranges. This spike asks which structure it
should keep them in, by building three and giving them the same work.

| Engine | Structure | Where |
| --- | --- | --- |
| `vector` | Held ranges in a vector kept in order | `app/vector.blood` |
| `btree` | Held ranges and free gaps in `std.BTreeMap` | `pkg/vm_allocator`, the package itself |
| `avl` | One AVL tree of free and held ranges, as rust-vmm's vm-allocator has it | `app/avl.blood` |

The AVL tree is written from a reading of vm-allocator's
`allocation_engine/interval_tree.rs`. It is not that code, and it keeps its
nodes in a vector where the original boxes each child.

## What the runner checks

```sh
spikes/p13/run.sh
```

1. **The engines agree.** The tests give all three the same requests and
   frees and require the same answer at every step: 18 hand-picked requests
   on a small pool, then 20,000 mixed ones. The AVL tree's order, balance,
   cached heights and coverage of the pool are checked as it goes.
2. **The tests can fail.** Four defects planted in the AVL tree, each of
   which must fail a test.
3. **Timings.** Each engine in four scenarios at four sizes, in the release
   profile. The numbers are printed. Two wide margins are checked.

| Scenario | Work |
| --- | --- |
| `comb` | Fill a pool of N pages by first fit, free every other page, take those back by exact address |
| `walk` | The same comb, then 200 first fits of two pages, each of which passes every one-page gap |
| `ends` | N ranges taken by last fit, then freed |
| `pools` | N pools of 30 ranges each: made, filled and partly emptied |

The record is in [docs/evidence/p13.md](../../docs/evidence/p13.md).
