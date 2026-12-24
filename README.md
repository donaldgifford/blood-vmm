# blood-vmm

blood-vmm explores reusable virtualization components written in Blood,
inspired by [rust-vmm](https://github.com/rust-vmm). The first target is
Linux x86_64 with KVM. The proposed smoke guest writes `B` to port `0xe9`
and halts. A separate busy guest will test bounded shutdown.

This repository is in the feasibility stage. There is no runnable VMM yet.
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

Apache-2.0
