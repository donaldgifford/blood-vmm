# PKG-07 • `vm_superio`

Recorded 2026-12-31. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record: it covers the `vm_superio` task of Phase 2 in [IMPL-0002](../impl/0002-delivery-roadmap.md).

```yaml
id: PKG-07
status: PASS
revision: 2d2e768
host: Linux 6.18.68 x86_64, Intel VT-x with unrestricted guest, 16 CPUs, /dev/kvm read-write
compiler_and_flags: blood 0.0.26 (9278c48e, store vintage 33f2e756), development and release profiles
header_manifest: null
commands: ["tests/run.sh", "just blood"]
expected: "The package passes its tests alone in both profiles, needs nothing from the host, and a guest on real KVM sends and receives text through its serial port on the machine's bus"
observed: "150 of 150 tests passed in both profiles, 21 of them for vm_superio. 51 misuse cases were rejected with the expected diagnostic and no other, and 7 correct-use controls were accepted. 119 of 119 planted defects compiled and failed at least one test, 35 of them in vm_superio. The guest echoed 31 bytes through the port, raised two interrupts and one reset, and halted, with the same transcript in both profiles"
artifacts: ["pkg/vm_superio/", "examples/serial_guest/", "tests/refused/vm_superio/", "tests/run.sh"]
platform_symbols: []
capabilities: []
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "vm_superio is Pure. It has no dependency and no FFI"
reviewer: pending
```

## What was built

The package follows rust-vmm's vm-superio, whose `serial.rs`, `i8042.rs` and `lib.rs` were read on 2026-12-31 from its main branch.

- **`Serial`** is a 16550A serial port: the eight registers a guest sees, the divisor latch, loop mode, a receive queue of 64 bytes, and the receive and transmit interrupts.
- **`Serial.read` and `Serial.write`** are a guest's access to a register. **`Serial.enqueue_raw_bytes`** gives the port bytes from outside and returns how many it took.
- **`SerialState`** is everything a port holds. `Serial.state` saves it and `Serial.from_state` restores it, raising again each interrupt that was enabled and pending.
- **`I8042`** is a keyboard controller that models one command: `0xFE` written to its command register raises the reset line. Every read is zero.
- **`Failed { why }`** is the one failure, with three reasons: the line could not be raised, a byte could not be sent, or the queue is full.
- The package has no dependency and no `ffi` block.

## How it differs in shape from vm-superio

| vm-superio | Here | Why |
| --- | --- | --- |
| `Serial<T: Trigger, EV: SerialEvents, W: Write>` holds its trigger, events and writer | `Serial` holds a number, and calls the `Trigger` and `Line` services with it | A service with a layer is how this repository injects what a package does not own. One layer can serve several ports |
| `Trigger` trait at the crate root | `Trigger` service, used by both devices | The same split |
| `SerialEvents` trait with four methods, and a writer | `Line` service: `out` for a byte and `event` with an `Event` of four cases | One service for the port's own surroundings |
| `VecDeque<u8>` for the receive queue | `std.VecDeque<u8>` | The same structure |
| `Error<E>` carries the trigger's or writer's error | `Failed { why }` carries which step failed | A service operation here returns whether it worked, not an error value |

Behaviour was copied case by case, including two that the upstream comments do not make obvious:

- **A read of the data register clears the pending receive bit even when bytes remain.** No second interrupt comes until the bit is clear and more bytes arrive, or the enable register is written.
- **The transmit interrupt follows a byte that could not be sent.** The write still fails.

## Tests

21 tests, written after the 17 in `serial.rs` and the 2 in `i8042.rs`. They run against a layer that records every trigger, byte and event.

- Reset state, output order, receive order, and when the data-ready bit clears.
- Each interrupt is raised once while pending, on its cause and on being enabled with its cause present.
- Loop mode, the divisor latch, the modem status wiring in loop mode, and registers that ignore a write.
- The queue takes 64 bytes: a longer run is cut, and a full queue fails.
- A byte that cannot go out, and a trigger that cannot be raised.
- Save and restore, a state with 64 and with 65 bytes, and which pending interrupts a restore raises.
- The reset command, other commands and registers, and a reset that cannot be raised.

## Planted defects

35 in this package: 31 in the serial port and 4 in the controller. Each compiled and failed at least one test on its first run.

## Misuse cases

Six that must be refused, and one control that must be accepted.

| Case | Refused as |
| --- | --- |
| Build a `Serial` by hand | `privacy_violation` |
| Build an `I8042` by hand | `privacy_violation` |
| Read the receive queue | `sealed_field_read` |
| Set a pending interrupt bit | `sealed_field_write` |
| Call the private `raise` | `unbound_name` |

The count of 51 across the gate includes these five refusals. The sixth file is the control.

## The example

`examples/serial_guest` puts a `Serial` at port `0x3F8` and an `I8042` at port `0x60` on a machine's port bus. The host feeds the port 31 bytes before the guest starts. The guest enables both interrupts, reads the line status, echoes each byte until none is left, writes the reset command and halts.

```text
given=31
out=hello from a blood serial port
interrupts=2
resets=1
reads=31
sent=31
lost=0
emptied=1
exit=halted
teardown=ok
```

- **Two interrupts, not 32.** Enabling them raised each once. The guest never reads the identification register, so both stay pending and nothing more is raised.
- **The port lives in a `Shared<Mutex<Serial>>` in the device layer,** because a layer's operations cannot change plain layer state. The layer states `needs { vm_superio.Line, vm_superio.Trigger }` on its header.

## Not covered

The first three are tasks in Phase 3 of [IMPL-0002](../impl/0002-delivery-roadmap.md), and the clock is named in Phase 7.

- **Interrupts are counted, not delivered.** `machine` has no interrupt controller yet, so the guest polls. Nothing injects an interrupt into a vCPU.
- **A reset is counted, not acted on.** The example's `Trigger` layer does not stop the vCPU.
- **Input while the guest runs.** The host feeds the port before the run. Feeding it from another thread during a run was not tried.
- **The PL031 clock,** vm-superio's third device. It is an Arm device that reads the host clock, and this repository builds for x86_64 only.
- **A Linux guest's serial driver.** The guest here is 26 bytes of machine code.
- **Baud rate, word length and parity have no effect,** as upstream. The registers hold what is written.
- **One Intel host, one kernel and one compiler.**
