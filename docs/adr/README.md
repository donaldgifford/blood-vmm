# Architecture Decision Records (ADRs)

This directory contains Architecture Decision Records documenting significant
technical decisions.

## What are ADRs?

ADRs document **technical implementation decisions** for specific architectural
components. Each ADR focuses on a single decision and includes:

- **Context**: The problem or constraint that led to this decision
- **Decision**: What was chosen and why
- **Consequences**: Trade-offs, pros, and cons
- **Alternatives**: Other options that were considered

## Creating a New ADR

```bash
docz create adr "Your ADR Title"
```

## ADR Status

- **Proposed**: Under discussion, not yet approved
- **Accepted**: Approved and being implemented or already implemented
- **Deprecated**: No longer relevant or superseded
- **Superseded by ADR-XXXX**: Replaced by another ADR

<!-- BEGIN DOCZ AUTO-GENERATED -->
## All ADRs

<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
| ID | Title | Status | Date | Author | Link |
| --- | --- | --- | --- | --- | --- |
| ADR-0001 | Tie guest RAM to KVM slots with borrowed pins inside a machine layer | Accepted | 2026-12-29 | Donald Gifford | [0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md](0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) |
| ADR-0002 | Stop a running vCPU with a blocked signal and the KVM signal mask | Accepted | 2026-12-30 | Donald Gifford | [0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md](0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) |
| ADR-0003 | Serve each vCPU from one call that a control value steers | Accepted | 2026-12-30 | Donald Gifford | [0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md](0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) |
<!-- markdownlint-restore -->
<!-- END DOCZ AUTO-GENERATED -->
