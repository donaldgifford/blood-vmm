# Evidence

One record per Phase 0 experiment. The fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). Capability IDs refer to [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md).

| Experiment | Status | Record |
| --- | --- | --- |
| P00 | PASS | [p00.md](p00.md) |
| P01 | PASS | [p01.md](p01.md) |
| P02 | PASS | [p02.md](p02.md) |
| P03 | PASS | [p03.md](p03.md) |
| P04 | PASS | [p04.md](p04.md) |
| P04b | PASS | [p04b.md](p04b.md) |
| P05 | PASS | [p05.md](p05.md) |
| P06 | PASS | [p06.md](p06.md) |
| P07 | PASS | [p07.md](p07.md) |
| P08 | PASS | [p08.md](p08.md) |
| P11 | PASS | [p11.md](p11.md) |
| P12 | PASS | [p12.md](p12.md) |
| P13 | PASS | [p13.md](p13.md) |
| P14 | PASS | [p14.md](p14.md) |
| PKG-01 | PASS | [pkg-01.md](pkg-01.md) |
| PKG-02 | PASS | [pkg-02.md](pkg-02.md) |
| PKG-03 | PASS | [pkg-03.md](pkg-03.md) |
| PKG-04 | PASS | [pkg-04.md](pkg-04.md) |
| PKG-05 | PASS | [pkg-05.md](pkg-05.md) |
| PKG-06 | PASS | [pkg-06.md](pkg-06.md) |
| PKG-07 | PASS | [pkg-07.md](pkg-07.md) |
| PKG-08 | PASS | [pkg-08.md](pkg-08.md) |
| PKG-09 | PASS | [pkg-09.md](pkg-09.md) |
| PKG-10 | PASS | [pkg-10.md](pkg-10.md) |
| PKG-11 | PASS | [pkg-11.md](pkg-11.md) |

## Reruns

Spikes are rerun on every toolchain upgrade. A record keeps the compiler it was first written against. Changes in behaviour are noted in the record.

| Date | Blood | Result | Changes |
| --- | --- | --- | --- |
| 2026-12-29 | 0.0.26 (9278c48e) | P00 to P05 PASS | [P00](p00.md): the compiler now refuses an undeclared dependency. [P04](p04.md): reading a private field from another package is now refused |
| 2026-12-31 | 0.0.29 (60aab0c7) | P00 to P08, P04b, P11 to P14 and the package gate PASS | None. No source file changed. 0.0.27 and 0.0.28 were skipped: [INV-0006](../investigation/0006-compare-bloodvm-with-blood-vmm.md) |
| 2027-01-01 | 0.0.30 (b47e811c) | P00 to P08, P04b, P11 to P14 and the package gate PASS | None. No source file changed, no refused case changed its diagnostic, and `blood lint` gives the same advice as on 0.0.29 |
