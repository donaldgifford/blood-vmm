# blood-vmm documentation

Start with the setup investigation and the proposed RFC. The first milestone is a reproducible Linux x86_64 workspace for the low-level Blood packages. They underpin the future `blood-vmm` library. A Firecracker-style application is a downstream project. Phase 0 has started. P00, P01 and P05 have results.

| Document | Purpose |
| --- | --- |
| [INV-0001](investigation/0001-prepare-blood-vmm-for-phase-0.md) | Prepare blood-vmm for Phase 0 |
| [RFC-0001](rfc/0001-build-reusable-kvm-components-in-blood.md) | Build reusable KVM components in Blood |
| [DESIGN-0001](design/0001-kvm-ownership-and-execution.md) | KVM ownership and execution |
| [DESIGN-0002](design/0002-repository-layout-and-package-boundaries.md) | Repository layout and package boundaries |
| [IMPL-0001](impl/0001-phase-0-feasibility-experiments.md) | Phase 0 feasibility experiments |
| [IMPL-0002](impl/0002-delivery-roadmap.md) | Delivery roadmap |
| [INV-0002](investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) | Evaluate Blood and rust-vmm precedents |
| [INV-0003](investigation/0003-measure-the-linux-x8664-kvm-abi.md) | Measure the Linux x86_64 KVM ABI |
| [INV-0004](investigation/0004-adversarially-review-the-initial-documentation-set.md) | Adversarial review of this documentation set |
| [INV-0005](investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) | Track which packages are pure Blood and which need a wrapper |

Experiment results are under [evidence](evidence/README.md). The spikes that produce them are in `spikes/` at the repository root.

The original proposal is preserved under `archive/ingest/` at the repository root. Record accepted decisions in [ADRs](adr/README.md).
