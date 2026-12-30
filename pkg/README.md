# Packages

The Blood packages of blood-vmm. Each is tested by itself. The package map and the allowed dependencies are in [DESIGN-0002](../docs/design/0002-repository-layout-and-package-boundaries.md).

| Package | What it holds | State |
| --- | --- | --- |
| `vmm_sys` | Owned descriptors and mappings over one host service, with a live layer and a fake layer | First version |
| `kvm_bindings` | The KVM requests, layouts, capability IDs and exit reasons the first guest needs, for x86_64 | Hand-written subset, checked against the kernel headers |

The workspace is rooted at the repository root in `workspace.blood`.

```sh
blood test --db "$scratch"   # every package test, from the repository root
just test-pkg                # the package gate
```

The package gate is `tests/run.sh`. It runs the tests in both profiles, checks dependencies against `tests/allowed-deps.txt`, checks that each misuse case under `tests/refused/` is rejected by the compiler, and checks that each planted defect makes the tests fail.

## Writing against these packages

- An `Fd` and a `Mapping` are linear. Each must be closed or freed on every path. A `?` that would leave one behind does not compile. Handle the failure in `try` and release the value first.
- `close` and `free` return an error number and consume the owner either way.
- Tests that need no host provide `vmm_sys.Ledger.Memory` and `vmm_sys.Os.Fake`, then ask `vmm_sys.Audit` what is left.
