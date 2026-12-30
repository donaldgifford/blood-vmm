# PKG-01 • `vmm_sys` and `kvm_bindings`

Recorded 2026-12-30. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record, not a spike: it covers the first task of Phase 1 in [IMPL-0002](../impl/0002-delivery-roadmap.md).

```yaml
id: PKG-01
status: PASS
revision: b97ce49
host: Linux 6.18.68 x86_64, 16 CPUs. KVM is not used
compiler_and_flags: blood 0.0.26 (9278c48e, store vintage 33f2e756), development and release profiles
header_manifest: null
commands: ["tests/run.sh"]
expected: "Both packages pass their tests alone in both profiles, depend on nothing they may not, reject misuse at compile time, and fail their tests when a defect is planted"
observed: "26 of 26 tests passed in both profiles. The dependency check passed. 11 misuse cases were rejected with the expected diagnostic and the correct-use control was accepted. 9 of 9 planted defects failed at least one test"
artifacts: ["pkg/vmm_sys/", "pkg/kvm_bindings/", "tests/conformance/kvm_abi/", "tests/refused/vmm_sys/", "tests/run.sh"]
platform_symbols: ["open", "close", "mmap", "munmap", "memcpy"]
capabilities: [C02, C03, C04, C05]
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "Both packages are pure Blood. kvm and vm_memory can be built on them"
reviewer: pending
```

## What was built

- **`vmm_sys`** owns descriptors and mappings. `Fd` and `Mapping` are linear, so each must be closed or freed on every path. Host calls go through one keyed service, `Os`, that only this package can call. `Os.Live` calls libc. `Os.Fake` keeps a ledger and takes injected failures.
- **`kvm_bindings`** holds 14 request numbers, 3 capability IDs, 8 exit reasons, 2 I/O directions and 9 layouts for x86_64. It has no code beyond zero constructors and no FFI.
- **`kvm_abi`** is a test package. It links a C oracle built against the kernel headers and compares every constant, size and alignment, then round-trips each layout through C in both directions. The C is never linked into `kvm_bindings`.

## Tests

| Group | Tests | What they show |
| --- | --- | --- |
| `vmm_sys` on the fake host | 10 | One open and one close per descriptor. One map and one unmap per mapping. A failed open or map leaves nothing. A failed close or unmap is reported. Bounds are checked. A shared mapping outlives its descriptor |
| `vmm_sys` on Linux | 7 | The same owners against real `open`, `close`, `mmap` and `munmap`, including `ENOENT`, `EBADF` and `ENOMEM`, and 100 map and unmap cycles that reuse one address |
| `kvm_abi` | 9 | Constants, sizes, alignments, layout round trips, union overlap and zero padding |

## Misuse the compiler rejects

Each case is a separate package that depends on `vmm_sys`.

| Case | Diagnostic |
| --- | --- |
| Dropping an `Fd` or a `Mapping` | `linear_not_consumed` |
| A `?` that would leave a `Mapping` behind | `linear_not_consumed` |
| Closing an `Fd` twice, or using a `Mapping` after `free` | `use_after_move` |
| Freeing a `Mapping` while its span is borrowed | `live_view` |
| Copying a span out of its mapping | `not_copyable` |
| Building an `Fd` or a `Mapping` from numbers | `privacy_violation` |
| Calling the host service directly | `privacy_violation` |
| Reading the descriptor number as a field | `sealed_field_read` |

## Planted defects

Each defect was applied to a copy of the workspace. The tests had to fail.

| Defect | Tests that failed |
| --- | --- |
| A mapping is never unmapped | 5 of 26 |
| A descriptor is never closed | 7 of 26 |
| The write bound ignores the offset | 1 |
| The read bound ignores the offset | 1 |
| A zero-length mapping reaches the host | 1 |
| Two register fields swapped | 1 |
| One request number changed | 1 |
| One exit reason changed | 1 |
| The signal mask set shortened | 1 |

The read-bound defect passed every test on its first run. A test for a read across the end of a mapping was added, and the defect then failed.

## Findings

- **`?` cannot leave a linear value behind.** `m.write(..)?` with `m` still owned does not compile. The caller catches the failure, frees the mapping, and fails again. This is stricter than the spikes showed and it is the behaviour the design wants.
- **`kvm_signal_mask` ends in a flexible array.** Its C size is 4. The Blood layout appends the kernel's eight-byte set and is 12 bytes. The oracle caught the difference, and the test now states it.
- **A workspace at the repository root does not disturb the spikes.** Each spike still checks and runs alone.

## Not covered

- **`Fd.adopt` is trusted.** Any package can wrap a number it does not own. The compiler cannot check the promise. `kvm` needs the call for descriptors that `ioctl` returns.
- **The fake ledger is test support inside `vmm_sys`.** It is public so that other packages' fake hosts can report to it.
- **`kvm_bindings` is hand-written.** DESIGN-0002 calls for generated output before the subset grows. No generator exists.
- **No test needs KVM.** The request numbers are compared with the headers, not exercised.
- **One host and one compiler.**
