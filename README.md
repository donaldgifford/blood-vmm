# blood-vmm

We are building reusable virtualization packages in Blood, inspired by
[rust-vmm](https://github.com/rust-vmm). We start with Linux x86_64 host
operations, KVM bindings, typed KVM calls and guest memory. These packages
will support the `blood-vmm` library. A future `blood-firecracker` could use
that library to build a microVM application.

Packages are written in Blood first, with direct FFI to system libraries
such as libc. Where Blood cannot yet express an operation, a Rust or C
wrapper is recorded in an ADR and tracked in the
[package tracker](docs/investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md).
C probes are independent verification tools.
The first integration example, `examples/hello_guest`, uses the public
packages to run a guest that writes `B` to port `0xe9` and halts, and to
pause, resume and stop one from another thread.

There is no runnable VMM yet. The feasibility experiments for a single-vCPU
guest pass, and the packages built so far are in [`pkg/`](pkg/README.md):
`vmm_sys`, `kvm_bindings`, `kvm`, `vm_memory`, `vm_device`, `vm_allocator`,
`vm_superio`, `linux_loader` and `machine`. A guest that uses them is in
[`examples/hello_guest`](examples/hello_guest/main.blood), a board layout
in [`examples/board_plan`](examples/board_plan/main.blood), and a guest that
talks through a serial port in
[`examples/serial_guest`](examples/serial_guest/main.blood), and the load plan
of a Linux kernel in [`examples/load_kernel`](examples/load_kernel/main.blood). Run the
package gate and the experiments with `just test`.
Start with the [setup investigation](docs/investigation/0001-prepare-blood-vmm-for-phase-0.md)
and the [architecture and implementation plans](docs/index.md).

## Check the documentation

```sh
mise install
mise exec -- docz validate --strict
```

The repository tool list covers documentation and maintenance. Pinning
the Blood build environment and setting up KVM testing are part of P00.
The original planning files are preserved in `archive/ingest/`.

## License

Not yet chosen. The project will probably be multi-licensed, as Rust is,
to align with Blood and its other dependencies.
