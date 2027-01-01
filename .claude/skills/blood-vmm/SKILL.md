---
name: blood-vmm
description: Blood patterns this repository has verified by experiment - FFI call shapes for ioctl, C struct and union layouts, owned mmap mappings, linear descriptor owners, borrowed slots, keyed host services with fake layers, and the conventions for Phase 0 spikes and evidence records. Use when writing or reviewing Blood code in blood-vmm, adding a spike, binding a libc or KVM call, or designing who owns a descriptor, mapping or memory slot.
---

# blood-vmm patterns

Each pattern names the spike that proved it. Read the spike before copying the pattern. Results apply to the Blood version in that spike's evidence record under `docs/evidence/`.

## FFI

| Need | Pattern | Proven in |
| --- | --- | --- |
| A variadic C call such as `ioctl` | One binding per argument shape on the same symbol: `...arg: u64`, `...value: T`, `...mut value: T` | `spikes/p01` |
| A KVM request with no argument | `ioctl_word(fd, request, 0)`. KVM refuses `KVM_RUN`, `KVM_GET_API_VERSION` and others with `EINVAL` unless the third argument is zero, and a two-argument binding passes whatever the register held | `spikes/p07` |
| errno | `fails { std.os.Errno }` on the binding. A second binding with no `fails` row returns the raw value | `spikes/p01`, `spikes/p03` |
| A C struct | `@repr(C) @derive(Copy) pub struct`, padding written as fields | `spikes/p02` |
| A C union | `@repr(C, union) struct`. Reaching a struct member needs `std.Unsafe` | `spikes/p02` |
| Raw bytes of a mapping | `std.ffi.Ptr.from_raw<u8>(addr).read()`, `MutPtr.write`, under `std.Unsafe`, after a bounds check | `spikes/p03` |
| A C string | `c"/dev/kvm"` | `spikes/p05` |
| A C call from a forked task | Declare the service `shareable extern service` | `spikes/p08` |
| Stop a thread blocked in `KVM_RUN` | Block the signal in the main thread first, `KVM_SET_SIGNAL_MASK` with an empty set in the worker, a stop flag in an `Atomic`, then `tgkill`. `KVM_RUN` returns `EINTR`, and `sigtimedwait` takes the pending signal. No handler | `spikes/p08` |
| Memory the kernel writes | A service with `len`, `get` and `put`. A live layer does checked `Ptr` reads, a fixture layer holds a `Vec<u8>`. The reader never holds an address | `spikes/p06` |
| A dependency that links C | `Dep { name: "x", allow_ffi: true }` in the package that depends on it | `spikes/p06` |

- A package needs an `ffi` block in `package.blood` to use `std.Unsafe`, and must list every symbol. A missing grant passes `blood check` and is refused at `blood test`.
- There is no offset query. Prove field positions by round trip against a C fixture built from the real headers.

## Ownership

| Need | Pattern | Proven in |
| --- | --- | --- |
| A resource released exactly once | `linear struct` with `priv` fields and a `close(move x)` | `spikes/p03`, `spikes/p04` |
| Release on every path | `defer Owner.close(move x)` right after acquiring | `spikes/p03` |
| Stop other packages calling a public service | Every operation takes a key struct with a `priv` field | `spikes/p04` |
| Hide a descriptor number | A `priv` field. Another package cannot read, write or build through it | `spikes/p04` |
| A fake host for tests | An ordinary `service` with a real layer and a fake layer. An `extern service` cannot be replaced | `spikes/p04` |
| Fake state | `std.sync.Shared<std.sync.Mutex<T>>` in the layer, read and written with `Shared.with_mutex` | `spikes/p04` |

Borrowing across packages, all from `spikes/p04b`:

| Need | Pattern |
| --- | --- |
| Tie one resource's life to another's | A `linear struct` with a `view` field. The source cannot be moved or released until the holder is consumed |
| Give a linear value back on failure | Return `Result<T, Owner>` and `return .Err(move owner)` |
| Allow an action only after another happened | A proof struct with a `priv` field that only the first action returns |
| Hold a value and something that borrows it | A layer with `let` steps in order and a `defer` for each. A struct cannot |
| Lend an owned value to another package | Return `view T` and let the other package wrap it in its own struct |
| Change a set of borrowers at run time inside a layer | One linear reservation that borrows the whole source and keeps plain numbers in a `Shared<Mutex<T>>`. A value with a `view` cannot go in a mutex |
| End borrowers that need a proof from their owner's close | One linear struct holding the owner and a `Vec` of borrowers, ended by one function. Separate `defer`s cannot pass the proof | 
| Lend to a worker thread | A plain struct inside the linear owner. A `fork` cannot borrow a `linear` value |
| Stop a plain struct being copied out of its owner | An unused `priv seal: std.sync.Atomic<u8>` field. It blocks `.clone()` and `.to_owned()` and stays shareable |

- A loan ends at the holder's last use, not at the end of the block. Make the holder linear if the loan must last until an explicit release.
- A layer's operations cannot change plain layer state. Use `Shared<Mutex<T>>`.
- A layer `defer` is one direct call that takes the state by `move`.

## Things that bite

- Another package cannot `match` on an enum that can hold a type with `priv` fields (`privacy_violation`). Export a function that takes it apart, such as `Step.split`.
- A layer with linear state cannot be provided directly inside a `fork` block (`worker_violation`). Put the `provide` in a function the `fork` calls.
- A layer for a `shareable service` cannot need `std.Unsafe`. Move bytes with a `memcpy` binding in its `extern service`.
- A workspace member must be a real directory inside the workspace. `../other` and symlinks are refused. Spikes that share code share a workspace.
- A layer operation cannot take a `mut` borrow of layer state, so a layer cannot run a vCPU it holds. `Vcpu.run` needs `mut` to keep a second run out while a reply is owed.
- A layer operation cannot return a value that borrows layer state (`view_escapes`). A vCPU borrows its VM, so a layer cannot hand one out. Create, run and close it in a function the layer operation calls, with the layer state passed in as plain parameters.
- Tie an owner to whatever the kernel keeps alive behind it, not to the descriptor alone. A VM and its slots live while any vCPU descriptor is open. `tests/conformance/kvm_lifetime/` shows a guest reading freed RAM when that is ignored.
- A layer parameter with interior mutability, such as a struct holding an `Atomic`, must be a parameter of the enclosing function, not a local (`layer_captures_borrow`).
- A layer's `let` and `defer` each take one direct call with no nested arguments. Wrap anything else in a helper (`unsupported construct: layer_step`). A layer's state name must differ from every operation name.
- A private function of another package is reported as `unbound_name`, not as a privacy violation.
- A value that holds a borrow is not `Portable`, so it cannot go in a `Mutex` or a `Shared<Mutex>` (`trait_impl`). A mutex in a layer cannot supply a `mut` borrow of a vCPU.
- A layer operation can take a closure, and the closure can take a `mut` borrow of a local the operation made. A closure type cannot name a failure and a service operation cannot be generic (`not_built_yet`), so such a closure returns a `Result`.
- A `Channel` and a struct of `Atomic` fields can each be shared by view with a forked worker.
- To keep something alive across requests from another thread, own it as a local of one long call and steer that call through a shared control value. Put what is wanted and a request count in one atomic word, and acknowledge by count. `spikes/p12/` has the working shape and `pkg/machine/control.blood` the built one.
- A struct that holds a `Channel` must be consumed, even when it is not declared `linear`. Give it a `release` that takes it apart and releases the channel, and release it on every path, including after a `?`.
- Integer arithmetic traps on overflow in both profiles (`integer_overflow`). Compare last addresses, not ends, and write `len - 1 > MAX - base` before any `base + len`. `str` has no `+`: interpolate.
- Look in std before writing a data structure: `blood map --sig std/btree` lists `BTreeMap` and `BTreeSet`. They walk upward only. For a walk from the top, keep a second tree under a reversed key, as `pkg/vm_allocator/address.blood` does.
- For a small set that is built once and searched often, a sorted `Vec` with a binary search beat `std.BTreeMap` at every size tried up to 1,024 (`docs/evidence/pkg-06.md`). `pkg/vm_device/bus.blood` has the shape.
- A fixed array is a local buffer with no allocation: `let buf: [u8; 8] = [0; 8]`, passed as `mut buf[0..n]`. A function cannot return a slice of a field of its argument (`view_escapes`), so copy out through a `mut [u8]` parameter.
- To wait for another thread, block on a `Channel` and check the state again after each receive. Send on every path that ends what is waited for, including failures before it starts.
- A layer that calls another service states it on its header: `layer Devices.Uart: vm_device.Devices needs { vm_superio.Line } { ... }`. Its operations cannot (`service_wiring`). `examples/serial_guest` has a device layer that holds a `Shared<Mutex<Serial>>` and calls the port inside `with_mutex`.
- std has `VecDeque`. Bytes to text is `std.text.from_utf8_lossy`, and text to bytes is `std.bytes.of_str`.
- A new KVM request, constant or structure goes in the allowlist `tools/kvm-bindgen/gen.c`, then `just kvm-bindings`. The generator stops when a field's offset, size or signedness is not what the Blood declaration lays out. Hand-written helpers live in `pkg/kvm_bindings/x86_64/extra.blood`.
- A C structure that ends in a flexible array is declared with a fixed number of entries and a count: `FLEX` and `END_FLEX` in `gen.c`. The package refuses a count above the room before the host call. `docs/evidence/pkg-09.md`.
- To test a request that sets vCPU state, have a small real-mode guest read the state and write it to a port. `KVM_SET_FPU` before the guest has used the FPU does not reach the guest on the recorded host, and it never sets MXCSR. Saving and restoring FPU state needs the XSAVE requests.
- `tests/run.sh` runs a planted defect against the tests of its own package and of the packages that depend on it, several defects at a time. `DEFECT_JOBS=1` plants them one by one and `GATE_TIMES=1` lists the slowest. Do not raise the default of four without comparing failure counts with a serial run: at eight, timing tests in `machine` changed their answers.
- A `priv` item in one test file is not visible from another test file of the same package. Tests that share a rig go in the same file.
- A layer parameter cannot be a local of the function that holds the `provide`: the compiler reports `layer_captures_borrow`. Take the value as a parameter of that function.
- In `tests/run.sh` a planted defect must compile. Inside the double-quoted `sed` there, `&` is the match and `\&` is a literal ampersand.
- To stop a `for_each` or `for_each_range` early, `fail` from the closure and catch it around the call. Write the call with no `?`: with one, the compiler reports that nothing can fail.
- A `match` cannot change what it looks at (`match mut x` is a syntax error). To hold one of several mutable things, give each its own field.
- A `priv fn Type.name` was not found as a method (`dot_call`) from a test in the same namespace. Write a test-only helper as a plain `priv fn name(x: Type)`.
- Compare structures before choosing one: `spikes/p13/` runs three allocator engines through the same requests and times them.
- Writing a private field of another package is `sealed_field_write`, and reading one is `sealed_field_read`.
- A planted defect that does not compile shows as `refused` tests, not failed ones. In a `sed` expression inside double quotes, `\&` is a literal ampersand and a bare `&` is the match.
- A value that borrows another cannot be moved into the same call as the value it borrows (`live_view`). End the borrower in one call, then release the lender.
- A `priv` layer is private to its file, not its package. Put a test-only layer in the test file that provides it.
- `Vec.insert` can fail, which would lose a linear element. Use `push`.
- A `catch` that names one failure passes the rest on with `_ => ?`.
- Mark a test that needs hardware with `@tag("kvm")` and leave it out with `--skip-tag kvm`. A test that skips inside its body draws the `conditional_assert` lint warning.
- `blood map --deps` names directories under a nested workspace member, such as `pkg/kvm_bindings/x86_64`. `tools/depcheck` cuts each side back to its member.
- `?` cannot leave a live linear value behind (`linear_not_consumed`). Catch the failure with `try`, release the value, then `fail` again. For several fallible steps on one owner, put them in a helper that borrows it.
- A C structure that ends in a flexible array member, such as `kvm_signal_mask`, has a C `sizeof` of its header only. Compare the Blood layout with the header size plus the tail.
- A buffer for a `mut out: [u8]` parameter is a `Vec<u8>` passed as `mut buf[0..n]`. A `[u8]` binding cannot be passed as `mut`.
- A linear value must be consumed on every path, including a failed `assert`. Put the scenario in a helper with `defer` and assert on what it returns.
- `try expr` wraps one failure type. With two, use `try { expr? } catch { A { .. } => .., B { .. } => .. }`.
- A workspace member's `package.blood` may not set `toolchain`. It belongs in `workspace.blood`.
- `region` is a keyword. Name the variable something else.
- zsh: never name a shell variable `path`.

## Spikes

- One directory per experiment in IMPL-0001: `spikes/pNN/` with `README.md` and `run.sh`.
- `run.sh` copies sources to a temporary directory, passes `--db` there, runs development and release profiles, and prints one `RESULT PNN PASS|FAIL|BLOCKED` line. It exits non-zero on failure.
- Every spike has negative controls: a planted error that must fail, or misuse the compiler must refuse. Check the diagnostic code, not only the exit status.
- A spike that needs `/dev/kvm` reports BLOCKED and exits zero without it.
- Add the directory to `blood_roots` in the `justfile`.
- Record the result in `docs/evidence/pNN.md`, then update the tables in INV-0005, the checkbox in IMPL-0001 and both index READMEs. List where the spike differs from its task.
