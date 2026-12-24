# blood-vmm

**Proposal for review • 23 December 2026 • Linux x86_64 first**

Can Blood own the KVM lifecycle from opening a descriptor to tearing down a
guest? The first proof is one byte of port output followed by a halt. The second
is stopping a vCPU that would otherwise run forever. Together they test the two
sides of the API that matter most to a caller.

| Document                                     | Use it to                                                            |
| -------------------------------------------- | -------------------------------------------------------------------- |
| [RFC 0001](docs/01-blood-vmm-rfc.md)         | Decide whether to fund the feasibility work and where to stop        |
| [Runtime design](docs/02-runtime-design.md)  | Review ownership, host calls, exit handling and teardown             |
| [Repository design](docs/03-repository.md)   | Assign packages, dependency rules, generation and CI                 |
| [Phase 0 experiments](docs/04-phase-zero.md) | Run twelve experiments with negative cases and evidence requirements |
| [Implementation roadmap](docs/05-roadmap.md) | Schedule parallel work and merge dependent changes in order          |
| [Prior work](docs/06-prior-work.md)          | Trace decisions to rust-vmm, Blood and the Linux API                 |
| [C baseline](docs/07-abi-baseline.md)        | Reproduce the local header measurements and design the comparison    |

Start with work item P00, then split the ABI, memory, thread and exit-decoding
work. Only the C header sample has been executed here. All Blood and KVM
outcomes remain open.

The archive contains documentation only. Its root mirrors the proposed
repository so links work after extraction. Package names and interfaces are
proposals.
