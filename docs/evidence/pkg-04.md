# PKG-04 • The worker lifecycle in `machine`

Recorded 2026-12-30. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record: it covers the worker lifecycle task of Phase 2 in [IMPL-0002](../impl/0002-delivery-roadmap.md), built as [ADR-0003](../adr/0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) decides.

```yaml
id: PKG-04
status: PASS
revision: b8d44d8
host: Linux 6.18.68 x86_64, Intel VT-x with unrestricted guest, 16 CPUs, /dev/kvm read-write
compiler_and_flags: blood 0.0.26 (9278c48e, store vintage 33f2e756), development and release profiles
header_manifest: null
commands: ["tests/run.sh"]
expected: "A guest served by Machine.run can be paused, resumed and stopped from another thread through the public packages, without recreating its vCPU, and the checks for that can fail"
observed: "101 of 101 tests passed in both profiles, 21 of them on real KVM. 41 misuse cases were rejected with the expected diagnostic and no other, and 5 correct-use controls were accepted. 51 of 51 planted defects failed at least one test. The example paused and resumed one guest 100 times with no write during any pause and a write after every resume, in both profiles. Its trace and its 1,000 machines are as PKG-03 recorded"
artifacts: ["pkg/machine/control.blood", "pkg/machine/run.blood", "pkg/machine/machine_tests.blood", "examples/hello_guest/", "tests/refused/machine/", "tests/run.sh"]
platform_symbols: []
capabilities: [C05, C07, C08]
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "The worker lifecycle is in machine in pure Blood, for one vCPU"
reviewer: pending
```

## What changed

- **`Machine.run` is the vCPU's whole session.** It still creates the vCPU, serves it and closes it, on the calling thread. Before every entry it now reads the control, and while a pause is wanted the thread is parked.
- **`Control` replaces `StopHandle`.** `pause` waits until the worker has parked and reports false if the session ended first. `resume` and `stop` do not wait. `over` says whether the session has ended, and `stopping` whether the last request was a stop.
- **`StopHandle.request` returned the error number from sending the signal.** `Control.stop` returns nothing. The request is recorded before the signal is sent, and the worker reads it before every entry.
- **The exit dispatch did not change.**

## Where the build differs from P12

| P12 | `machine` | Why |
| --- | --- | --- |
| The channel is passed beside the control | The control holds the channel | One value to share with the worker |
| The control is an ordinary value | The control is linear and has `release` | A struct that holds a channel must be consumed |
| `pause` only | `ask_pause` and `has_parked` as well | A request that does not wait lets a test park a worker before it first enters the guest, and lets a caller ask several workers before waiting for any |
| A closed channel is reported as its own code | A closed channel ends the session as stopped | Only `release` closes it, and nothing could wake the worker again |
| The session counts entries | No count | The tests watch the device instead |

## Tests

Six new tests, 28 for `machine` in all.

| Test | Host | What it shows |
| --- | --- | --- |
| A worker asked to pause parks before it enters the guest, and a resume lets it run | Fake, two threads | No `run` call while parked. The guest's write arrives after the resume |
| A stop reaches a parked worker | Fake, two threads | The session ends as stopped with no `run` call |
| The last request before the run is the one that counts | Fake | Pause then resume runs the guest. Pause then stop does not. No signal is sent with no worker |
| A pause asked after the session ended | Fake | `pause` returns false and does not wait |
| A paused guest does not run, and a resumed one goes on | KVM | 30 pauses of a guest that writes on every pass. No write during any pause, and a write after every resume |
| A guest that never exits is paused, resumed and stopped while parked | KVM | 30 pauses that only the signal can deliver, then a stop while parked |

The `machine` tests ran 8 more times in each profile with no failure.

## Planted defects

Ten for the control, in place of the three for `StopHandle`.

| Defect | Caught by |
| --- | --- |
| The stop request is never read | 4 fake tests |
| The run does not accept the stop signal | 2 fake tests |
| A request signals when no worker is running | 2 fake tests |
| A pause of an ended session reports success | 1 fake test |
| An ended session is not marked over | 2 fake tests |
| A resume does not wake a parked worker | 1 fake test, which the runner timed out |
| A stop does not wake a parked worker | 1 fake test, which the runner timed out |
| A worker parks and does not acknowledge | 2 fake tests, which the runner timed out |
| A request sends no signal to a worker in the guest | 1 KVM test, which the runner timed out |
| A pause is acknowledged and the guest goes on | 1 fake test and 1 KVM test |

The four that leave a thread waiting are run against the `machine` tests only, with a limit of 90 seconds. The test runner timed each waiting test out itself, so that limit was not reached.

## Misuse cases

Two new ones, 11 for `machine` in all.

| Case | Diagnostic |
| --- | --- |
| Storing an acknowledgement in the control by hand | `sealed_field_read` |
| Calling the function that reads the request and parks | `unbound_name` |

The cases that forged a stop handle and cleared its flag now forge a control and overwrite its word.

## Not covered

- **Requests from two threads at once.** One thread made requests in every test.
- **More than one vCPU.** Still open, as ADR-0003 says.
- **Reading registers or guest RAM while paused.** Nothing outside the worker can reach either.
- **The wait in `pause` is a busy loop.** With no session yet it spins until one starts. Its length was not measured.
- **Pause latency** was not measured.
- **A defect that fails to compile counts as caught.** The first version of one defect here did, and was only seen by reading the counts. The gate does not check for it.
- **Thread pool growth under load**, which [P12](p12.md) saw, was not looked at again. The example's pauses mode does not count mappings.
- **One Intel host, one kernel and one compiler.**
