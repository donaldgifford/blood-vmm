# Spikes

One directory per Phase 0 experiment from
[IMPL-0001](../docs/impl/0001-phase-0-feasibility-experiments.md). A spike
calls the platform directly and uses no package structure, so a failure
points at Blood and not at a package design. P04 and P04b are the exceptions: they
use several packages because their question is what another package can do.

Each spike has a `run.sh` that prints one `RESULT Pnn PASS|FAIL|BLOCKED` line
and exits non-zero on failure. `just test` runs them all. Spikes stay after
their packages pass. They are rerun on every compiler upgrade.

| Spike | Question | Needs KVM |
| --- | --- | --- |
| [p00](p00/) | Can we reproduce a native build? | No |
| [p01](p01/) | Can Blood issue correctly shaped calls? | No |
| [p02](p02/) | Do our layouts match the kernel? | No |
| [p03](p03/) | Can we own stable guest memory? | No |
| [p04](p04/) | Can we prevent resource misuse? | No |
| [p04b](p04b/) | Can owners stay in separate packages? | No |
| [p05](p05/) | Can we open KVM and create a VM? | Yes. Reports BLOCKED without it |
| [p06](p06/) | Can we decode exits safely? | No |
| [p07](p07/) | Can a real guest emit a byte and halt? | Yes. Reports BLOCKED without it |
| [p08](p08/) | Can we interrupt a busy guest? | Yes. Reports BLOCKED without it |
| [p11](p11/) | Can we repeat, fail and recover? | For half. Reports BLOCKED without it |

Results are recorded under [docs/evidence](../docs/evidence/).
