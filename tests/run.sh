#!/usr/bin/env bash
#
# Package gate: everything `just test-pkg` checks for the packages under pkg/
# and the example under examples/.
#
#   1. Every test passes in the development and release profiles.
#   2. No package uses a package that tests/allowed-deps.txt does not list.
#   3. Each misuse case under tests/refused/PACKAGE is rejected by the
#      compiler with the diagnostic its cases.txt names.
#   4. Each planted defect below makes the tests fail. A defect the tests
#      accept means the tests do not cover it. A defect runs the tests of
#      the package it is in and of every package that depends on that one,
#      and DEFECT_JOBS of them run at once.
#   5. The kernel still keeps a VM alive behind an open vCPU, which is what
#      the vCPU's borrow of its VM guards against.
#   6. The guest example prints what the P07 C reference prints, and runs
#      1,000 machines in one process with nothing left behind, as P11 did.
#   7. The board example prints the plan in examples/board_plan/expected.txt.
#   8. The serial example, a guest that echoes text through a vm_superio
#      port on real KVM, prints examples/serial_guest/expected.txt.
#   9. pkg/kvm_bindings/x86_64/abi.blood is what tools/kvm-bindgen prints
#      from the kernel headers, and a copy edited by hand is refused.
#  10. The loader example plans the load of the pinned kernel as
#      examples/load_kernel/expected.txt says, and refuses one cut short.
#      It downloads the kernel on its first run.
#
# Tests named "linux:" call the host. Tests tagged `kvm` need a /dev/kvm this
# user can open. Without one they are left out, the defects that only they
# can catch are skipped, steps 5 and 6 are skipped, and the result says so.
#
# A defect marked `kvm:` can be caught only by a KVM test. One marked
# `fake:` is run without the KVM tests, because with them it would spin a
# guest that nothing can stop, or because it is in a package no KVM test
# reaches. One marked `hangs:` leaves a thread waiting
# for ever, so only the machine tests are run and they get HANG_LIMIT.
# A defect must compile: one the compiler refuses is counted as a failure of
# the gate, because no test judged it.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "${HERE}/.." && pwd)"
readonly ROOT

# description|file|sed expression that plants a defect
readonly DEFECTS=(
  "mapping never unmapped|pkg/vmm_sys/mapping.blood|s/^    Os.unmap(key(), span.addr, span.len)\$/    0 * (span.addr + span.len).to_i32()/"
  "descriptor never closed|pkg/vmm_sys/fd.blood|s/^    Os.close(key(), raw)\$/    0 * raw/"
  "write bound ignores the offset|pkg/vmm_sys/mapping.blood|s/data.len() > m.span.len - at/data.len() > m.span.len/"
  "read bound ignores the offset|pkg/vmm_sys/mapping.blood|s/out.len() > m.span.len - at/out.len() > m.span.len/"
  "zero-length mapping reaches the host|pkg/vmm_sys/mapping.blood|s/if len == 0 { fail/if len == 1 { fail/"
  "two register fields swapped|pkg/kvm_bindings/x86_64/abi.blood|0,/^    pub rip: u64\$/s//    pub rflags_tmp: u64/; 0,/^    pub rflags: u64\$/s//    pub rip: u64/; s/^    pub rflags_tmp: u64\$/    pub rflags: u64/"
  "one request number changed|pkg/kvm_bindings/x86_64/abi.blood|s/^pub const KVM_SET_USER_MEMORY_REGION: u64 = 0x4020AE46\$/pub const KVM_SET_USER_MEMORY_REGION: u64 = 0x4020AE47/"
  "one exit reason changed|pkg/kvm_bindings/x86_64/abi.blood|s/^pub const KVM_EXIT_HLT: u32 = 5\$/pub const KVM_EXIT_HLT: u32 = 6/"
  "kvm:signal mask given the wrong length|pkg/kvm/host.blood|s/SignalMask { len: 8, sigset: set }/SignalMask { len: 4, sigset: set }/"
  "API version not checked|pkg/kvm/lib.blood|s/if got != kvm_bindings.x86_64.KVM_API_VERSION {/if got == -77 {/"
  "slot never removed|pkg/kvm/lib.blood|s/if Host.set_slot(key(), p.vm_fd, p.slot, 0, 0, 0) != 0 {/if p.slot == 4096 {/"
  "pin accepts any VM|pkg/kvm/lib.blood|s/if p.vm_fd != vm.fd.raw() { return .Err(move p) }/if p.slot == 4096 { return .Err(move p) }/"
  "pin accepts any proof|pkg/kvm/lib.blood|s/if p.vm_fd != proof.fd { return .Err(move p) }/if p.slot == 4096 { return .Err(move p) }/"
  "interrupted run treated as a failure|pkg/kvm/vcpu.blood|s/if code == vmm_sys.EINTR { return/if code == -4 { return/"
  "I/O data may lie inside the exit record|pkg/kvm/exit.blood|s/if at < kvm_bindings.x86_64.RUN_EXIT_END || at > len/if at > len/"
  "I/O data may run off the page|pkg/kvm/exit.blood|s/ || size > len - at { fail/ { fail/"
  "I/O count of zero accepted|pkg/kvm/exit.blood|s/if count == 0 { fail/if count == 99999 { fail/"
  "I/O width of three accepted|pkg/kvm/exit.blood|s/if width != 1 \&\& width != 2 \&\& width != 4 { fail/if width > 4 { fail/"
  "MMIO length of nine accepted|pkg/kvm/exit.blood|s/if len == 0 || len > 8 { fail/if len == 0 || len > 9 { fail/"
  "too-long reply written|pkg/kvm/exit.blood|s/if data.len() != r.size { return .Err(move r) }/if data.len() < r.size { return .Err(move r) }/"
  "stop signal number unchecked|pkg/kvm/vcpu.blood|s/if number < 1 || number > 64 { fail/if number > 640 { fail/"
  "kvm:stop signal stays masked in KVM_RUN|pkg/kvm/host.blood|s/let word = now.bits\[0\] \& ~(1u64 << (signal.to_u64() - 1))/let word = now.bits[0] | (1u64 << (signal.to_u64() - 1))/"
  "kvm:immediate_exit never set|pkg/kvm/vcpu.blood|s/let value: u8 = if on { 1 } else { 0 }/let value: u8 = if on { 0 } else { 0 }/"
  "kvm:interrupt controllers never created|pkg/kvm/host.blood|s/Raw.ioctl_word(vm, kvm_bindings.x86_64.KVM_CREATE_IRQCHIP, 0)/Raw.ioctl_word(vm, kvm_bindings.x86_64.KVM_CHECK_EXTENSION, 0)/"
  "kvm:timer never created|pkg/kvm/host.blood|s/let _ = Raw.ioctl_pit(vm, kvm_bindings.x86_64.KVM_CREATE_PIT2, config)?/let _ = config.flags/"
  "kvm:interrupt line never raised|pkg/kvm/host.blood|s/let line = kvm_bindings.x86_64.IrqLevel { irq, level }/let line = kvm_bindings.x86_64.IrqLevel { irq, level: 0 }/"
  "kvm:interrupt goes to the next line|pkg/kvm/host.blood|s/let line = kvm_bindings.x86_64.IrqLevel { irq, level }/let line = kvm_bindings.x86_64.IrqLevel { irq: irq + 1, level }/"
  "pulse leaves the line high|pkg/kvm/lib.blood|s/let down = Host.set_irq_line(key(), vm.fd.raw(), irq, 0)/let down = Host.set_irq_line(key(), vm.fd.raw(), irq, 1)/"
  "pulse leaves the line alone after a failed raise|pkg/kvm/lib.blood|s/let down = Host.set_irq_line(key(), vm.fd.raw(), irq, 0)/let down = if up != 0 { up } else { Host.set_irq_line(key(), vm.fd.raw(), irq, 0) }/"
  "kvm:kernel not told how many CPUID leaves fit|pkg/kvm/host.blood|s/cpuid.nent = kvm_bindings.x86_64.CPUID_ENTRIES.to_u32()/cpuid.nent = 1/"
  "supported CPUID leaf count unchecked|pkg/kvm/lib.blood|s/if cpuid.nent.to_u64() > kvm_bindings.x86_64.CPUID_ENTRIES { fail/if cpuid.nent.to_u64() > 100000 { fail/"
  "CPUID leaf count unchecked before the host call|pkg/kvm/vcpu.blood|s/if cpuid.nent.to_u64() > kvm_bindings.x86_64.CPUID_ENTRIES { fail/if cpuid.nent.to_u64() > 100000 { fail/"
  "register count unchecked before the host call|pkg/kvm/vcpu.blood|s/if msrs.nmsrs.to_u64() > kvm_bindings.x86_64.MSR_ENTRIES { fail/if msrs.nmsrs.to_u64() > 100000 { fail/"
  "the count of registers set is the count asked for|pkg/kvm/vcpu.blood|s/^    Host.set_msrs(key(), v.fd.raw(), msrs)?\$/    let _ = Host.set_msrs(key(), v.fd.raw(), msrs)?\n    msrs.nmsrs/"
  "kvm:CPUID never set|pkg/kvm/host.blood|s/let _ = Raw.ioctl_cpuid(vcpu, kvm_bindings.x86_64.KVM_SET_CPUID2, cpuid)?/let _ = cpuid.nent/"
  "kvm:registers never set|pkg/kvm/host.blood|s/Raw.ioctl_msrs(vcpu, kvm_bindings.x86_64.KVM_SET_MSRS, msrs)?.to_u32()/msrs.nmsrs/"
  "kvm:FPU never set|pkg/kvm/host.blood|s/let _ = Raw.ioctl_fpu(vcpu, kvm_bindings.x86_64.KVM_SET_FPU, fpu)?/let _ = fpu.fcw/"
  "kvm:local APIC never set|pkg/kvm/host.blood|s/let _ = Raw.ioctl_lapic(vcpu, kvm_bindings.x86_64.KVM_SET_LAPIC, lapic)?/let _ = lapic.regs.len()/"
  "overlap check ignores the region below|pkg/vm_memory/memory.blood|s/if at > 0 \&\& m.regions\[m.order\[at - 1\]\].end() > gpa { fail/if at > 0 \&\& m.regions[m.order[at - 1]].gpa() > gpa { fail/"
  "overlap check ignores where a new region ends|pkg/vm_memory/memory.blood|s/\.gpa() < gpa + len { fail BadRegion/.gpa() <= gpa { fail BadRegion/"
  "regions are searched in the order added|pkg/vm_memory/memory.blood|s/^    while i > at {\$/    while i > at \&\& at > i {/"
  "an access may run into a hole|pkg/vm_memory/memory.blood|s/if p == m.order.len() || m.regions\[m.order\[p\]\].gpa() != cur { fail/if p == m.order.len() { fail/"
  "an access may start above its region|pkg/vm_memory/memory.blood|s/^        if cur > end { fail OutOfRange { gpa } }\$/        if cur > end + 4096 { fail OutOfRange { gpa } }/"
  "unaligned length accepted|pkg/vm_memory/region.blood|s/if gpa % PAGE != 0 || len % PAGE != 0 { fail/if gpa % PAGE != 0 { fail/"
  "wrapping range accepted|pkg/vm_memory/region.blood|s/if len > MAX - gpa { fail/if len > MAX { fail/"
  "range check ignores the length|pkg/vm_memory/region.blood|s/ \&\& len <= r.map.len() - (gpa - r.gpa)$//"
  "a write that crosses regions repeats its first bytes|pkg/vm_memory/memory.blood|s/m.regions\[r\].write(gpa + done, data\[done..done + take\])?/m.regions[r].write(gpa + done, data[0..take])?/"
  "a read that crosses regions fills the front again|pkg/vm_memory/memory.blood|s/m.regions\[r\].read(gpa + done, mut out\[done..done + take\])?/m.regions[r].read(gpa + done, mut out[0..take])?/"
  "bus overlap check ignores where the new range ends|pkg/vm_device/bus.blood|s/b.ranges\[at\].base <= base + (len - 1) { fail/b.ranges[at].base <= base { fail/"
  "bus overlap check ignores the range below|pkg/vm_device/bus.blood|s/if at > 0 \&\& b.ranges\[at - 1\].base + (b.ranges\[at - 1\].len - 1) >= base { fail/if at > 0 \&\& b.ranges[at - 1].base >= base { fail/"
  "bus ranges are kept in the order registered|pkg/vm_device/bus.blood|s/^    while i > at {\$/    while i > at \&\& at > i {/"
  "bus access may run past its range|pkg/vm_device/bus.blood|s/if addr - r.base < r.len \&\& len <= r.len - (addr - r.base) { return Hit/if addr - r.base < r.len { return Hit/"
  "bus search stops one range early|pkg/vm_device/bus.blood|s/if b.ranges\[mid\].base <= addr { lo = mid + 1 }/if b.ranges[mid].base < addr { lo = mid + 1 }/"
  "bus width of three accepted|pkg/vm_device/bus.blood|s/if len != 1 \&\& len != 2 \&\& len != 4 \&\& len != 8 { fail/if len == 0 || len > 8 { fail/"
  "bus offset is the whole address|pkg/vm_device/bus.blood|s/return Hit { device: r.device, offset: addr - r.base }/return Hit { device: r.device, offset: addr }/"
  "bus read reaches the wrong device|pkg/vm_device/bus.blood|s/Devices.read(hit.device, hit.offset, mut data)/Devices.read(hit.device + 1, hit.offset, mut data)/"
  "alignment of three accepted|pkg/vm_allocator/address.blood|s/if align == 0 || align & (align - 1) != 0 { fail/if align == 0 { fail/"
  "exact request may end in the next range|pkg/vm_allocator/address.blood|s/.Some(gap) => if last <= gap.last { Spot/.Some(gap) => if base <= gap.last { Spot/"
  "exact request may run past the pool|pkg/vm_allocator/address.blood|s/if base < a.base || last > a.last { fail/if base < a.base { fail/"
  "a held address is taken for the gap above it|pkg/vm_allocator/address.blood|s/=> if base <= addr { .Some(Gap { base, last }) }/=> if base <= MAX { .Some(Gap { base, last }) }/"
  "first fit ignores the length|pkg/vm_allocator/address.blood|s/if start > hi || len - 1 > hi - start { return .None }/if start > hi { return .None }/"
  "first fit does not align|pkg/vm_allocator/address.blood|s/let start = if over == 0 { lo } else {/let start = if over < align { lo } else {/"
  "last fit may start below the gap|pkg/vm_allocator/address.blood|s/if start < lo { return .None }/if start > hi { return .None }/"
  "the gap below a new range is lost|pkg/vm_allocator/address.blood|s/if spot.gap.base < spot.at { add_gap/if spot.gap.base > spot.at { add_gap/"
  "the gap above a new range starts inside it|pkg/vm_allocator/address.blood|s/add_gap(mut a, last + 1, spot.gap.last) }/add_gap(mut a, last, spot.gap.last) }/"
  "part of a range can be freed|pkg/vm_allocator/address.blood|s/if a.held.get_cloned(r.base) != .Some(r.len) { fail/if a.held.get_cloned(r.base) == .None { fail/"
  "a freed range does not join the gap below|pkg/vm_allocator/address.blood|s/.Some(below) => { drop_gap(mut a, r.base - 1); base = below }/.Some(below) => { let _ = below }/"
  "a freed range does not join the gap above|pkg/vm_allocator/address.blood|s/.Some(above) => { drop_gap(mut a, above.last); last = above.last }/.Some(above) => { let _ = above }/"
  "a used gap stays in the falling tree|pkg/vm_allocator/address.blood|s/let _ = a.down.remove(MAX - last)/let _ = a.down.len()/"
  "IDs run past the last|pkg/vm_allocator/id.blood|s/if s.fresh > s.last.to_u64() { fail/if s.fresh > 0xFFFFFFFF { fail/"
  "a freed ID comes back highest first|pkg/vm_allocator/id.blood|s/match s.freed.pop_first() {/match s.freed.pop_last() {/"
  "an ID can be freed twice|pkg/vm_allocator/id.blood|s/if !s.freed.insert(id) { fail/if !s.freed.insert(id) \&\& id != id { fail/"
  "a 65th received byte is taken|pkg/vm_superio/serial.blood|s/let n = if bytes.len() < room { bytes.len() } else { room }/let n = bytes.len()/"
  "a full queue takes bytes without complaint|pkg/vm_superio/serial.blood|s/if room == 0 { fail Failed { why: .FullFifo } }/if room == 99 { fail Failed { why: .FullFifo } }/"
  "received bytes are taken in loop mode|pkg/vm_superio/serial.blood|s/if looped(s) || bytes.len() == 0 { return 0 }/if bytes.len() == 0 { return 0 }/"
  "received bytes do not set data ready|pkg/vm_superio/serial.blood|/^pub fn Serial.enqueue_raw_bytes/,/^}/s/    s.line_status = s.line_status | LSR_DATA_READY/    s.line_status = s.line_status | 0/"
  "received bytes raise no interrupt|pkg/vm_superio/serial.blood|/^pub fn Serial.enqueue_raw_bytes/,/^}/s/    received_data_interrupt(mut s)?/    let _ = s.port/"
  "a pending interrupt is raised again|pkg/vm_superio/serial.blood|s/if s.interrupt_enable \& enable != 0 \&\& s.interrupt_identification \& pending == 0 {/if s.interrupt_enable \& enable != 0 {/"
  "an interrupt is raised when it is not enabled|pkg/vm_superio/serial.blood|s/if s.interrupt_enable \& enable != 0 \&\& s.interrupt_identification \& pending == 0 {/if s.interrupt_identification \& pending == 0 {/"
  "a new interrupt leaves the none bit set|pkg/vm_superio/serial.blood|s/s.interrupt_identification = (s.interrupt_identification \& ~IIR_NONE) | bit/s.interrupt_identification = s.interrupt_identification | bit/"
  "clearing the last interrupt leaves the register at zero|pkg/vm_superio/serial.blood|s/if s.interrupt_identification == 0 { s.interrupt_identification = IIR_NONE }/if s.interrupt_identification == 0 { s.interrupt_identification = 0 }/"
  "a data read keeps the receive interrupt pending|pkg/vm_superio/serial.blood|s/^        del_interrupt(mut s, IIR_RDA)\$/        del_interrupt(mut s, 0)/"
  "data ready stays set when the queue empties|pkg/vm_superio/serial.blood|s/s.line_status = s.line_status \& ~LSR_DATA_READY/s.line_status = s.line_status \& ~0/"
  "an emptied queue is not reported|pkg/vm_superio/serial.blood|s/^            Line.event(s.port, .InBufferEmpty)\$/            Line.event(s.port, .BufferRead)/"
  "reading the identification register clears nothing|pkg/vm_superio/serial.blood|s/^        s.interrupt_identification = IIR_NONE\$/        s.interrupt_identification = pending \& ~IIR_FIFO/"
  "the identification register reads without its FIFO bits|pkg/vm_superio/serial.blood|s/let pending = s.interrupt_identification | IIR_FIFO/let pending = s.interrupt_identification | 0/"
  "the divisor latch does not hide the data register|pkg/vm_superio/serial.blood|s/if dlab(s) \&\& offset == DATA { s.baud_divisor_low = value; return }/if dlab(s) \&\& offset == DATA { s.baud_divisor_low = value }/"
  "the high divisor byte reads as the low one|pkg/vm_superio/serial.blood|s/if dlab(s) \&\& offset == IER { return s.baud_divisor_high }/if dlab(s) \&\& offset == IER { return s.baud_divisor_low }/"
  "all eight interrupt enable bits are kept|pkg/vm_superio/serial.blood|s/s.interrupt_enable = value \& IER_VALID/s.interrupt_enable = value/"
  "enabling an interrupt with its cause present raises nothing|pkg/vm_superio/serial.blood|s/if !s.input.is_empty() { received_data_interrupt(mut s)? }/if s.input.is_empty() { received_data_interrupt(mut s)? }/"
  "a lost byte raises no transmit interrupt|pkg/vm_superio/serial.blood|/let sent = Line.out/,/return/s/thr_empty_interrupt(mut s)?/if sent { thr_empty_interrupt(mut s)? }/"
  "a lost byte is reported as sent|pkg/vm_superio/serial.blood|s/Line.event(s.port, if sent { .OutByte } else { .TxLostByte })/Line.event(s.port, .OutByte)/"
  "a lost byte is not an error|pkg/vm_superio/serial.blood|s/if !sent { fail Failed { why: .Output } }/if !sent { return }/"
  "loop mode sends the byte out|pkg/vm_superio/serial.blood|s/^        if looped(s) {\$/        if looped(s) \&\& value == 0xFE {/"
  "loop mode takes a 65th byte|pkg/vm_superio/serial.blood|s/if s.input.len() < FIFO_SIZE {/if s.input.len() <= FIFO_SIZE {/"
  "loop mode leaves the modem status alone|pkg/vm_superio/serial.blood|s/if !looped(s) { return s.modem_status }/if looped(s) { return s.modem_status }/"
  "loop mode wires OUT1 to carrier detect|pkg/vm_superio/serial.blood|s/if s.modem_control \& MCR_OUT1 != 0 { msr = msr | MSR_RI }/if s.modem_control \& MCR_OUT1 != 0 { msr = msr | MSR_DCD }/"
  "a restored port takes 65 bytes|pkg/vm_superio/serial.blood|s/if st.in_buffer.len() > FIFO_SIZE { fail Failed { why: .FullFifo } }/if st.in_buffer.len() > FIFO_SIZE + 1 { fail Failed { why: .FullFifo } }/"
  "a restored port raises nothing|pkg/vm_superio/serial.blood|s/\&\& s.interrupt_identification \& IIR_RDA != 0 { raise(s)? }/\&\& s.interrupt_identification \& IIR_RDA != 0 { }/"
  "a saved state loses its received bytes|pkg/vm_superio/serial.blood|s/match s.input.get(i) { .Some(b) => in_buffer.push(b), .None => () }/match s.input.get(i) { .Some(_) => (), .None => () }/"
  "a failed trigger is not reported|pkg/vm_superio/serial.blood|s/if !Trigger.trigger(s.port) { fail Failed { why: .Trigger } }/let _ = Trigger.trigger(s.port)/"
  "the scratch register is read from line control|pkg/vm_superio/serial.blood|s/if offset == SCR { return s.scratch }/if offset == SCR { return s.line_control }/"
  "the reset line status says data is ready|pkg/vm_superio/serial.blood|s/line_control: 0x03, line_status: LSR_EMPTY_THR | LSR_IDLE,/line_control: 0x03, line_status: LSR_EMPTY_THR | LSR_IDLE | LSR_DATA_READY,/"
  "any command resets the CPU|pkg/vm_superio/i8042.blood|s/if offset == I8042_COMMAND \&\& value == I8042_RESET_CPU {/if offset == I8042_COMMAND {/"
  "the reset command resets from any register|pkg/vm_superio/i8042.blood|s/if offset == I8042_COMMAND \&\& value == I8042_RESET_CPU {/if value == I8042_RESET_CPU {/"
  "a reset raises line zero|pkg/vm_superio/i8042.blood|s/if !Trigger.trigger(d.line) { fail/if !Trigger.trigger(0) { fail/"
  "a failed reset is not reported|pkg/vm_superio/i8042.blood|s/if !Trigger.trigger(d.line) { fail Failed { why: .Trigger } }/let _ = Trigger.trigger(d.line)/"
  "every slot numbered zero|pkg/machine/lib.blood|s/b.vm.pin(i.to_u32(), reg.gpa(), reg.mapping())/b.vm.pin(0, reg.gpa(), reg.mapping())/"
  "failed slot removal not counted|pkg/machine/lib.blood|s/.Err(back) => { report(t, vmm_sys.EIO); left.push(move back) }/.Err(back) => { left.push(move back) }/"
  "failed VM close not counted|pkg/machine/lib.blood|s/report(t, proof.code)/report(t, 0 * proof.code)/"
  "failed RAM unmap not counted|pkg/machine/lib.blood|s/priv fn mem_end(move mem: vm_memory.Memory, t: Teardown) needs { vmm_sys.Os } { report(t, mem.free()) }/priv fn mem_end(move mem: vm_memory.Memory, t: Teardown) needs { vmm_sys.Os } { report(t, 0 * mem.free()) }/"
  "vCPU close failure not reported|pkg/machine/lib.blood|s/if closed != 0 { fail std.os.Errno { code: closed } }/if closed == -77 { fail std.os.Errno { code: closed } }/"
  "real mode entry unchecked|pkg/machine/arch/x86_64/setup.blood|s/if entry > 0xFFFF { fail/if entry > 0xFFFFF { fail/"
  "fake:stop request never read|pkg/machine/control.blood|s/if want == STOP { return .Stop }/if want == STOP \&\& c.signal.number() == 0 { return .Stop }/"
  "fake:run does not accept the stop signal|pkg/machine/run.blood|s/^    v.accept(c.signal)?\$/    let _ = v.runs()/"
  "fake:a request signals when no worker is running|pkg/machine/control.blood|s/if tid != 0 { let _ = c.signal.send(tid) }/let _ = c.signal.send(tid + 1)/"
  "fake:a pause of an ended session reports success|pkg/machine/control.blood|s/if c.over() { return false }/if c.over() { return true }/"
  "fake:an ended session is not marked over|pkg/machine/control.blood|s/c.over.store(1, .SeqCst)/c.over.store(0, .SeqCst)/"
  "hangs:fake:a resume does not wake a parked worker|pkg/machine/control.blood|s/if what != PAUSE { let _ = c.wake.send(0) }/if what == STOP { let _ = c.wake.send(0) }/"
  "hangs:fake:a stop does not wake a parked worker|pkg/machine/control.blood|s/if what != PAUSE { let _ = c.wake.send(0) }/if what == RUN { let _ = c.wake.send(0) }/"
  "hangs:fake:a worker parks and does not acknowledge|pkg/machine/control.blood|s/c.parked.store(word >> 2, .SeqCst)/let _ = word >> 2/"
  "hangs:kvm:a request sends no signal to a worker in the guest|pkg/machine/control.blood|s/if tid != 0 { let _ = c.signal.send(tid) }/if tid == -1 { let _ = c.signal.send(tid) }/"
  "a pause is acknowledged and the guest goes on|pkg/machine/control.blood|s/^        c.parked.store(word >> 2, .SeqCst)\$/&\n        if word != 0 { return .Enter }/"
  "hangs:fake:a parked worker does not wake a waiting pause|pkg/machine/control.blood|s/^        acknowledge(c)\$/        let _ = c.acks.len()/"
  "hangs:fake:an ended session does not wake a waiting pause|pkg/machine/control.blood|s/^    c.over.store(1, .SeqCst)\n    acknowledge(c)\$/XX/;/^priv fn ended/,/^}/s/^    acknowledge(c)\$/    let _ = c.acks.len()/"
  "fake:a session that fails before it starts is not marked over|pkg/machine/lib.blood|s/let _ = v.close(); ended(control); fail std.os.Errno { code } }/let _ = v.close(); fail std.os.Errno { code } }/"
  "a piece of long exit data is read from its start|pkg/kvm/exit.blood|s/for i in 0..out.len() { out\[i\] = d.big\[at + i\] }/for i in 0..out.len() { out[i] = d.big[i] }/"
  "exit data may be read past its end|pkg/kvm/exit.blood|s/if at > d.len || out.len() > d.len - at { return false }/if at > d.len { return false }/"
  "an exit field is read past what was copied|pkg/kvm/exit.blood|s/if at + bytes > h.len { fail BadExit { why: .Truncated } }/if at + bytes > HEAD { fail BadExit { why: .Truncated } }/"
  "fake:a string output skips every other access|pkg/machine/run.blood|s/^                at = at + w\$/                at = at + w + w/"
  "kvm:unclaimed read is zero|pkg/machine/run.blood|s/let small: \[u8; 8\] = \[OPEN_BUS; 8\]/let small: [u8; 8] = [0; 8]/"
  "kvm:a long unclaimed read is zero|pkg/machine/run.blood|s/for _ in 0..size { data.push(OPEN_BUS) }/for _ in 0..size { data.push(0) }/"
  "fake:a string input reads its first access only|pkg/machine/run.blood|s/^        at = at + width\$/        at = data.len()/"
  "kvm:MMIO write routed to the next address|pkg/machine/run.blood|s/let _ = write_or_drop(buses.mmio, addr, one\[0..n\]) }/let _ = write_or_drop(buses.mmio, addr + 1, one[0..n]) }/"
  "fake:a descriptor loses its granularity bits|pkg/machine/arch/x86_64/gdt.blood|s/(f \& 0xF0FF) << 40/(f \& 0x00FF) << 40/"
  "fake:a selector is four times its index|pkg/machine/arch/x86_64/gdt.blood|s/index.to_u16() \* 8/index.to_u16() * 4/"
  "fake:the long bit is read from the size bit|pkg/machine/arch/x86_64/gdt.blood|s/s.l = bit(entry, 53)/s.l = bit(entry, 54)/"
  "fake:a limit in pages is not scaled|pkg/machine/arch/x86_64/gdt.blood|s/if g == 1 { ((limit << 12)/if g == 2 { ((limit << 12)/"
  "fake:the page directory steps by 4 KiB|pkg/machine/arch/x86_64/long_mode.blood|s/(i << 21) | PRESENT_WRITABLE_LARGE/(i << 12) | PRESENT_WRITABLE_LARGE/"
  "fake:the top page table skips a level|pkg/machine/arch/x86_64/long_mode.blood|s/put_u64(mut pages, 0, (t.page_tables + 0x1000)/put_u64(mut pages, 0, (t.page_tables + 0x2000)/"
  "fake:long mode is enabled and not active|pkg/machine/arch/x86_64/long_mode.blood|s/out.efer | EFER_LME | EFER_LMA/out.efer | EFER_LME/"
  "fake:paging stays off|pkg/machine/arch/x86_64/long_mode.blood|s/out.cr0 | CR0_PE | CR0_PG/out.cr0 | CR0_PE/"
  "fake:the page table register points at the descriptors|pkg/machine/arch/x86_64/long_mode.blood|s/out.cr3 = t.page_tables/out.cr3 = t.gdt/"
  "fake:the stack segment is left as it was|pkg/machine/arch/x86_64/long_mode.blood|/^    out.ss = data\$/d"
  "fake:the descriptor table limit is one entry short|pkg/machine/arch/x86_64/long_mode.blood|s/out.gdt.limit = 31/out.gdt.limit = 23/"
  "fake:the hypervisor bit is not set|pkg/machine/arch/x86_64/cpu.blood|s/e.ecx = e.ecx | ECX_HYPERVISOR/e.ecx = e.ecx/"
  "fake:the APIC id is one byte low|pkg/machine/arch/x86_64/cpu.blood|s/(apic_id.to_u32() << 24)/(apic_id.to_u32() << 16)/"
  "fake:leaves past the count are changed|pkg/machine/arch/x86_64/cpu.blood|s/for i in 0..out.nent.to_u64() {/for i in 0..256 {/"
  "fake:the energy hint is kept|pkg/machine/arch/x86_64/cpu.blood|s/e.ecx \& ~ECX_ENERGY_BIAS/e.ecx/"
  "fake:fast strings are off|pkg/machine/arch/x86_64/cpu.blood|s/data: MISC_ENABLE_FAST_STRING }/data: 0 }/"
  "fake:nine boot registers are counted|pkg/machine/arch/x86_64/cpu.blood|s/out.nmsrs = 10/out.nmsrs = 9/"
  "fake:the refused register is named one early|pkg/machine/arch/x86_64/cpu.blood|s/msrs.entries\[set.to_u64()\].index/msrs.entries[set.to_u64() - 1].index/"
  "fake:a short count of registers is accepted|pkg/machine/arch/x86_64/cpu.blood|s/if set < msrs.nmsrs { fail MsrRefused/if set > msrs.nmsrs { fail MsrRefused/"
  "fake:the NMI pin takes the legacy controller|pkg/machine/arch/x86_64/cpu.blood|s/\& 0xF8) | APIC_MODE_NMI/\& 0xF8) | APIC_MODE_EXTINT/"
  "fake:a pin loses its other bits|pkg/machine/arch/x86_64/cpu.blood|s/(out.regs\[APIC_LVT0 + 1\] \& 0xF8)/(out.regs[APIC_LVT0 + 1] \& 0x00)/"
  "fake:the pins are read and written back unchanged|pkg/machine/arch/x86_64/cpu.blood|s/v.set_lapic(lint(v.lapic()?))?/v.set_lapic(v.lapic()?)?/"
  "fake:the FPU control word masks one exception fewer|pkg/machine/arch/x86_64/cpu.blood|s/out.fcw = 0x37F/out.fcw = 0x37E/"
  "kvm:the boot parameters go in the wrong register|pkg/machine/arch/x86_64/setup.blood|s/regs.rsi = boot_params/regs.rdi = boot_params/"
  "kvm:the stack pointer is not set|pkg/machine/arch/x86_64/setup.blood|s/regs.rsp = stack/regs.rsp = 0/"
  "fake:an entry at the end of the mapped GiB is accepted|pkg/machine/arch/x86_64/setup.blood|s/if entry >= IDENTITY_MAPPED || /if entry > IDENTITY_MAPPED || /"
  "fake:page tables off a page boundary are accepted|pkg/machine/arch/x86_64/setup.blood|s/t.page_tables % 0x1000 != 0/t.page_tables % 0x8 != 0/"
  "fake:the FPU is not set for a 64-bit start|pkg/machine/arch/x86_64/setup.blood|s/    v.set_fpu(boot_fpu())?/    let _ = boot_fpu()/"
  "fake:a 64-bit start does not identify the vCPU|pkg/machine/lib.blood|s/.Linux64 { .. } => identify(v, k, id)?/.Linux64 { .. } => ()/"
  "fake:the machine goes on after a refused boot register|pkg/machine/lib.blood|s/x86_64.MsrRefused { .. } => fail std.os.Errno { code: vmm_sys.EINVAL }/x86_64.MsrRefused { .. } => ()/"
  "fake:ELF magic unchecked|pkg/linux_loader/elf.blood|s/if !std.bytes.eq(image\[0..4\], \[0x7F, 0x45, 0x4C, 0x46\]) {/if image.len() == 1 {/"
  "fake:a 32-bit image is accepted|pkg/linux_loader/elf.blood|s/if image\[EI_CLASS\] != ELFCLASS64 {/if image[EI_CLASS] == 77 {/"
  "fake:a big-endian image is accepted|pkg/linux_loader/elf.blood|s/if image\[EI_DATA\] != ELFDATA2LSB {/if image[EI_DATA] == 77 {/"
  "fake:program header size unchecked|pkg/linux_loader/elf.blood|s/.to_u64() != PHDR_LEN { fail/.to_u64() == 7 { fail/"
  "fake:program headers may overlap the ELF header|pkg/linux_loader/elf.blood|s/if phoff < EHDR_LEN {/if phoff < 1 {/"
  "fake:an entry point one byte below high memory is accepted|pkg/linux_loader/elf.blood|s/if entry < low {/if entry + 1 < low {/"
  "fake:the load offset is not added to the entry point|pkg/linux_loader/elf.blood|s/match add(k, entry) { .Some(sum) => sum,/match add(k, entry) { .Some(sum) => sum - k,/"
  "fake:the load offset is not added to a piece|pkg/linux_loader/elf.blood|s/match add(k, paddr) { .Some(sum) => sum,/match add(k, paddr) { .Some(sum) => sum - k,/"
  "fake:a piece past the end of the image is accepted|pkg/linux_loader/elf.blood|s/if !inside(image, offset, filesz) {/if !inside(image, offset, 0) {/"
  "fake:a piece that ends with the image is refused|pkg/linux_loader/elf.blood|s/at <= image.len() \&\& len <= image.len() - at/at <= image.len() \&\& len < image.len() - at/"
  "fake:a piece longer in the file than in memory is accepted|pkg/linux_loader/elf.blood|s/if filesz > memsz {/if filesz > memsz + 1 {/"
  "fake:the end is the last segment and not the highest|pkg/linux_loader/elf.blood|s/if end > out.kernel_end { out.kernel_end = end }/out.kernel_end = end/"
  "fake:a segment with no file bytes becomes a piece|pkg/linux_loader/elf.blood|s/if kind != PT_LOAD || filesz == 0 {/if kind != PT_LOAD {/"
  "fake:an address sum that overflows is not seen|pkg/linux_loader/elf.blood|s/if a > U64_MAX - b { .None }/if a > U64_MAX { .None }/"
  "fake:any vendor is taken for the PVH note|pkg/linux_loader/elf.blood|s/\[0x58, 0x65, 0x6E, 0x00\]) {/image[at + NHDR_LEN..at + NHDR_LEN + PVH_NAME_LEN]) {/"
  "fake:note names are not padded to four bytes|pkg/linux_loader/elf.blood|s/let name_len = align4(namesz)/let name_len = namesz/"
  "fake:a PVH note too short for an address is accepted|pkg/linux_loader/elf.blood|s/if descsz < 4 {/if descsz < 1 {/"
  "fake:the PVH note is read when a load offset is given|pkg/linux_loader/elf.blood|s/.Some(_) => .Ignored,/.Some(_) => pvh_note(image, offset, filesz)?,/"
  "fake:a command line of no capacity is accepted|pkg/linux_loader/cmdline.blood|s/if capacity == 0 {/if capacity == 99999 {/"
  "fake:the terminating zero is not counted|pkg/linux_loader/cmdline.blood|s/let n = c.boot_args.len() + 1/let n = c.boot_args.len() + 0/"
  "fake:no space between two arguments|pkg/linux_loader/cmdline.blood|s/let between: u64 = if c.boot_args.is_empty() { 0 } else { 1 }/let between: u64 = if c.boot_args.is_empty() { 0 } else { 0 }/"
  "fake:a key may hold a space|pkg/linux_loader/cmdline.blood|s/if has(key, SPACE) {/if has(key, 0) {/"
  "fake:a key may hold an equals sign|pkg/linux_loader/cmdline.blood|s/if has(key, EQUALS) {/if has(key, 0) {/"
  "fake:a value with a space needs no quotes|pkg/linux_loader/cmdline.blood|s/if has(value, SPACE) \&\& !quoted(value) {/if has(value, 0) \&\& !quoted(value) {/"
  "fake:a quote inside a value is accepted|pkg/linux_loader/cmdline.blood|s/if quote_inside(value) {/if quote_inside(value) \&\& value.len() == 999 {/"
  "fake:control characters are printable|pkg/linux_loader/cmdline.blood|s/if b < SPACE || b > TILDE { return false }/if b > TILDE { return false }/"
  "fake:tabs and newlines at the ends are not trimmed|pkg/linux_loader/cmdline.blood|s/b == SPACE || (b >= 0x09 \&\& b <= 0x0D)/b == SPACE/"
  "fake:the init separator is not counted|pkg/linux_loader/cmdline.blood|s/{ INIT_ARGS_SEPARATOR_LEN } else { 1 }/{ 1 } else { 1 }/"
  "fake:arguments for init alone are accepted|pkg/linux_loader/cmdline.blood|s/\&\& !c.init_args.is_empty() { fail BadCmdline { why: .NoBootArgsInserted/\&\& c.capacity == 0 { fail BadCmdline { why: .NoBootArgsInserted/"
  "fake:a key with no values is accepted|pkg/linux_loader/cmdline.blood|s/if vals.len() == 0 {/if vals.len() == 99 {/"
  "fake:the second value follows no comma|pkg/linux_loader/cmdline.blood|s/if i > 0 { slug.push(COMMA) }/if i > 1 { slug.push(COMMA) }/"
  "fake:half a boot flag|pkg/linux_loader/boot_params.blood|s/put(mut b.page, HDR_BOOT_FLAG, 2, /put(mut b.page, HDR_BOOT_FLAG, 1, /"
  "fake:a memory map entry takes 24 bytes|pkg/linux_loader/boot_params.blood|s/priv const E820_ENTRY_LEN: u64 = 20/priv const E820_ENTRY_LEN: u64 = 24/"
  "fake:a 129th memory range is accepted|pkg/linux_loader/boot_params.blood|s/if n >= E820_MAX_ENTRIES {/if n > E820_MAX_ENTRIES {/"
  "fake:the memory range count is not raised|pkg/linux_loader/boot_params.blood|s/b.page\[E820_ENTRIES\] = (n + 1).to_u8()/b.page[E820_ENTRIES] = n.to_u8()/"
  "fake:a memory range kind is two bytes|pkg/linux_loader/boot_params.blood|s/put(mut b.page, at + 16, 4, kind.to_u64())/put(mut b.page, at + 16, 2, kind.to_u64())/"
  "fake:the command line size is written to its pointer|pkg/linux_loader/boot_params.blood|s/put(mut b.page, HDR_CMDLINE_SIZE, 4, size.to_u64())/put(mut b.page, HDR_CMD_LINE_PTR, 4, size.to_u64())/"
  "fake:the ramdisk size is dropped|pkg/linux_loader/boot_params.blood|s/put(mut b.page, HDR_RAMDISK_SIZE, 4, size.to_u64())/put(mut b.page, HDR_RAMDISK_SIZE, 4, 0)/"
)

# Seconds one test run may take. A planted defect can make a guest unstoppable.
readonly LIMIT=300
# Seconds the machine tests get under a defect that is expected to hang them.
# They take under ten seconds when they pass.
readonly HANG_LIMIT=90
limit="${LIMIT}"

# How many defects are planted at once. Each is its own copy of the
# workspace with its own compiler store. Set DEFECT_JOBS=1 to plant them one
# after another. Four gave the same failure counts as one on a 16 CPU
# workstation. Eight did not: two defects in machine were then caught by a
# different number of tests, one of them by a timeout, so a machine under
# that load can no longer tell a caught defect from a slow test.
# GATE_TIMES=1 also prints the slowest defects.
readonly DEFECT_JOBS="${DEFECT_JOBS:-4}"

# How many times each profile's trace is compared with the C reference.
readonly EXAMPLE_RUNS=20

if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  readonly HAVE_KVM=1
  readonly TAGS=()
else
  readonly HAVE_KVM=0
  readonly TAGS=(--skip-tag kvm)
fi

WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "${WORK}"' EXIT

failures=0

note() { printf '%s\n' "$*"; }

ok() { note "  ok    $1"; }

bad() {
  note "  FAIL  $1"
  failures=$((failures + 1))
}

# Copies the workspace, without spikes or documents, into a fresh directory.
stage() {
  local dir="${WORK}/$1"
  mkdir -p "${dir}"
  cp "${ROOT}/workspace.blood" "${dir}/"
  cp -r "${ROOT}/pkg" "${dir}/pkg"
  cp -r "${ROOT}/examples" "${dir}/examples"
  mkdir -p "${dir}/tests"
  cp -r "${ROOT}/tests/conformance" "${dir}/tests/conformance"
  printf '%s' "${dir}"
}

# Runs the tests in a directory and prints the summary line's counts.
counts() {
  local dir="$1"
  shift
  local out status=0
  out="$(cd "${dir}" && timeout "${limit}" blood --db "${dir}.db" test "${TAGS[@]}" "$@" 2>&1)" || status=$?
  if [[ "${status}" -eq 124 ]]; then
    printf 'hung'
    return
  fi
  grep -oE 'picked=[0-9]+ executed=[0-9]+ passed=[0-9]+ failed=[0-9]+ skipped=[0-9]+ refused=[0-9]+' <<< "${out}" | tail -n 1 || true
}

all_passed() {
  local picked executed passed
  picked="$(grep -oE 'picked=[0-9]+' <<< "$1" | cut -d= -f2)"
  executed="$(grep -oE 'executed=[0-9]+' <<< "$1" | cut -d= -f2)"
  passed="$(grep -oE 'passed=[0-9]+' <<< "$1" | cut -d= -f2)"
  [[ -n "${picked}" && "${picked}" -gt 0 && "${picked}" == "${executed}" && "${executed}" == "${passed}" ]]
}

run_tests() {
  local dir got profile
  note "== tests"
  if [[ "${HAVE_KVM}" -eq 0 ]]; then note "  no usable /dev/kvm: tests tagged kvm are left out"; fi
  dir="$(stage tests)"
  for profile in dev release; do
    if [[ "${profile}" == release ]]; then
      got="$(counts "${dir}" --release)"
    else
      got="$(counts "${dir}")"
    fi
    if all_passed "${got}"; then ok "${profile}: ${got}"; else bad "${profile}: ${got:-no summary}"; fi
  done
}

run_bindgen() {
  local dir
  note "== generated bindings"
  if "${ROOT}/tools/kvm-bindgen/run.sh" --check; then
    ok "abi.blood is what the generator prints, twice, and a wrong field stops it"
  else
    bad "abi.blood does not match the generator"
  fi
  # Control: a committed copy with one value changed by hand has to fail.
  dir="$(stage bindgen)"
  mkdir -p "${dir}/tools"
  cp -r "${ROOT}/tools/kvm-bindgen" "${dir}/tools/kvm-bindgen"
  sed -i 's/^pub const KVM_RUN: u64 = 0xAE80$/pub const KVM_RUN: u64 = 0xAE81/' "${dir}/pkg/kvm_bindings/x86_64/abi.blood"
  if "${dir}/tools/kvm-bindgen/run.sh" --check > /dev/null 2>&1; then
    bad "a hand-edited abi.blood was accepted"
  else
    ok "a hand-edited abi.blood is refused"
  fi
}

run_depcheck() {
  local dir
  note "== dependencies"
  dir="$(stage deps)"
  if "${ROOT}/tools/depcheck/depcheck.sh" "${dir}" "${HERE}/allowed-deps.txt" "${dir}.db"; then
    ok "every dependency is in tests/allowed-deps.txt"
  else
    bad "a dependency is not allowed"
  fi
  # Control: with one allowed pair removed, the check has to fail.
  grep -vxF 'kvm vmm_sys' "${HERE}/allowed-deps.txt" > "${WORK}/short-deps.txt"
  if "${ROOT}/tools/depcheck/depcheck.sh" "${dir}" "${WORK}/short-deps.txt" "${dir}.db" > /dev/null 2>&1; then
    bad "a dependency missing from the list was accepted"
  else
    ok "a dependency missing from the list is refused"
  fi
}

# One consumer package per case, in a workspace with every package under
# pkg/. A case passes when the compiler reports the named diagnostic, no
# other kind of diagnostic, and the text the case asks for.
run_refused() {
  local list group name want text dir out kinds members deps
  note "== refused at compile time"
  members="$(grep -oE '"pkg/[a-z_]+"' "${ROOT}/workspace.blood" | paste -sd, - | sed 's/,/, /g')"
  deps="$(grep -oE '"pkg/[a-z_]+"' "${ROOT}/workspace.blood" | sed -E 's|"pkg/([a-z_]+)"|Dep { name: "\1", allow_ffi: true }|' | paste -sd, - | sed 's/,/, /g')"
  for list in "${HERE}"/refused/*/cases.txt; do
    group="$(basename "$(dirname "${list}")")"
    while read -r name want text; do
      [[ -z "${name}" || "${name}" == \#* ]] && continue
      dir="${WORK}/refused-${group}-${name}"
      mkdir -p "${dir}/case"
      cp -r "${ROOT}/pkg" "${dir}/pkg"
      printf 'Workspace {\n    members: [%s, "case"]\n    toolchain: "0.0.30"\n}\n' "${members}" > "${dir}/workspace.blood"
      printf 'Package {\n    name: "consumer"\n    version: "0.1.0"\n    deps: [%s]\n}\n' "${deps}" > "${dir}/case/package.blood"
      cp "${HERE}/refused/${group}/${name}.blood" "${dir}/case/lib.blood"
      out="$(cd "${dir}" && blood --db "${dir}.db" check 2>&1 || true)"
      kinds="$(grep -oE 'rejected [a-z_]+' <<< "${out}" | cut -d' ' -f2 | sort -u | paste -sd, - || true)"
      if [[ "${want}" == ok ]]; then
        if grep -q '^ok: check' <<< "${out}"; then ok "${group}: ${name} is accepted"; else bad "${group}: ${name} should be accepted, got ${kinds}"; fi
      elif [[ "${kinds}" != "${want}" ]]; then
        bad "${group}: ${name}: want ${want}, got ${kinds:-accepted}"
      elif [[ -n "${text}" ]] && ! grep -qF -- "${text}" <<< "${out}"; then
        bad "${group}: ${name}: ${want} does not mention: ${text}"
      else
        ok "${group}: ${name} (${want})"
      fi
    done < "${list}"
  done
}

# Prints the packages whose tests can reach FILE: the package that holds it
# and every package that depends on that one, directly or not. A test in any
# other package cannot call the changed code, because the compiler refuses a
# dependency the manifest does not declare. Packages with no tests are left
# out.
targets_for() {
  local file="$1" member name dep changed=1
  local -A deps=() reach=()
  local -a members=()
  mapfile -t members < <(grep -oE '"(pkg|tests/conformance)/[a-z_]+"' "${ROOT}/workspace.blood" | tr -d '"')
  for member in "${members[@]}"; do
    name="${member##*/}"
    deps["${name}"]="$(grep -oE 'Dep \{ name: "[a-z_]+"' "${ROOT}/${member}/package.blood" | grep -oE '"[a-z_]+"' | tr -d '"' | paste -sd' ' - || true)"
    if [[ "${file}" == "${member}/"* ]]; then reach["${name}"]=1; fi
  done
  while [[ "${changed}" -eq 1 ]]; do
    changed=0
    for name in "${!deps[@]}"; do
      [[ -n "${reach[${name}]:-}" ]] && continue
      for dep in ${deps[${name}]}; do
        if [[ -n "${reach[${dep}]:-}" ]]; then
          reach["${name}"]=1
          changed=1
          break
        fi
      done
    done
  done
  for member in "${members[@]}"; do
    name="${member##*/}"
    if [[ -n "${reach[${name}]:-}" ]] && compgen -G "${ROOT}/${member}/*_tests.blood" > /dev/null; then
      printf '%s\n' "${name}"
    fi
  done
}

# Plants defect N and writes its verdict to ${WORK}/defect-N.verdict as one
# line: "ok", "bad" or "skip", a tab, and the text to print.
defect() {
  local n="$1" entry="$2" what file expr dir got hangs=0 start="${SECONDS}"
  local -a only=()
  local out="${WORK}/defect-${n}.verdict"
  IFS='|' read -r what file expr <<< "${entry}"
  limit="${LIMIT}"
  if [[ "${what}" == hangs:* ]]; then
    what="${what#hangs:}"
    hangs=1
  fi
  if [[ "${what}" == fake:* ]]; then
    what="${what#fake:}"
    only=(--skip-tag kvm)
  fi
  if [[ "${what}" == kvm:* ]]; then
    what="${what#kvm:}"
    if [[ "${HAVE_KVM}" -eq 0 ]]; then
      printf 'skip\t%s: only a KVM test can catch it\n' "${what}" > "${out}"
      return
    fi
  fi
  dir="$(stage "defect-${n}")"
  sed -i "${expr}" "${dir}/${file}"
  if cmp -s "${dir}/${file}" "${ROOT}/${file}"; then
    printf 'bad\t%s: the defect was not planted\n' "${what}" > "${out}"
    return
  fi
  if [[ "${hangs}" -eq 1 ]]; then
    limit="${HANG_LIMIT}"
    only+=(machine)
  else
    mapfile -t -O "${#only[@]}" only < <(targets_for "${file}")
  fi
  got="$(counts "${dir}" "${only[@]}")"
  rm -rf "${dir}" "${dir}.db"
  printf '%s %s\n' "$((SECONDS - start))" "${what}" > "${WORK}/defect-${n}.time"
  if [[ "${got}" == hung ]]; then
    printf 'ok\t%s: the tests hung and were stopped\n' "${what}" > "${out}"
  elif [[ "${got}" != *"refused=0" ]]; then
    # A defect the compiler refuses was never put to a test, so it says
    # nothing about the tests. Plant one that compiles.
    printf 'bad\t%s: the defect does not compile (%s)\n' "${what}" "${got:-no summary}" > "${out}"
  elif [[ -n "${got}" ]] && ! all_passed "${got}"; then
    printf 'ok\t%s: %s\n' "${what}" "${got}" > "${out}"
  else
    printf 'bad\t%s: tests still pass (%s)\n' "${what}" "${got:-no summary}" > "${out}"
  fi
}

# Plants every defect, DEFECT_JOBS at a time, and prints the verdicts in the
# order of the list. Each defect runs only the tests of the packages that
# can reach the changed file.
run_defects() {
  local entry kind text n=0 running=0
  note "== planted defects"
  for entry in "${DEFECTS[@]}"; do
    n=$((n + 1))
    if [[ "${running}" -ge "${DEFECT_JOBS}" ]]; then
      wait -n || true
      running=$((running - 1))
    fi
    defect "${n}" "${entry}" &
    running=$((running + 1))
  done
  wait
  for ((n = 1; n <= ${#DEFECTS[@]}; n++)); do
    if ! IFS=$'\t' read -r kind text 2> /dev/null < "${WORK}/defect-${n}.verdict"; then
      bad "defect ${n}: no verdict was written"
      continue
    fi
    case "${kind}" in
      ok) ok "${text}" ;;
      skip) note "  skip  ${text}" ;;
      *) bad "${text}" ;;
    esac
  done
  if [[ -n "${GATE_TIMES:-}" ]]; then
    note "  slowest defects, in seconds:"
    cat "${WORK}"/defect-*.time | sort -rn | head -n 12 | sed 's/^/    /'
  fi
}

# The value after KEY= in the output of the example's cycles mode.
field() { grep -oE "^$2=.*" <<< "$1" | head -n 1 | cut -d= -f2- || true; }

expect() {
  if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1: want '$2', got '$3'"; fi
}

run_kernel() {
  local out
  note "== kernel: a VM outlives its descriptor while a vCPU is open"
  if [[ "${HAVE_KVM}" -eq 0 ]]; then
    note "  skip  no usable /dev/kvm"
    return
  fi
  cc -std=gnu11 -O2 -Wall -Wextra -Werror "${HERE}/conformance/kvm_lifetime/vm_outlives_fd.c" -o "${WORK}/vm_outlives_fd"
  out="$(timeout 20 "${WORK}/vm_outlives_fd" 2>&1 || true)"
  expect "the guest reads memory mapped after its VM descriptor closed" \
    "run=0 exit=2 guest_read=0x99" "$(tail -n 1 <<< "${out}")"
}

run_example() {
  local dir profile want other got out status i good
  note "== guest example"
  dir="$(stage example)"
  for profile in dev release; do
    if (cd "${dir}" && blood --db "${dir}.db" build hello_guest.main "--${profile}" -o "${WORK}/hello-${profile}" > "${WORK}/hello-${profile}.log" 2>&1); then
      ok "${profile}: builds through public packages only"
    else
      bad "${profile}: build failed"
      sed 's/^/        /' "${WORK}/hello-${profile}.log" | head -n 20
      return
    fi
  done
  if [[ "${HAVE_KVM}" -eq 0 ]]; then
    note "  skip  no usable /dev/kvm: the example was built and not run"
    return
  fi

  cc -std=gnu11 -O2 -Wall -Wextra -Werror "${ROOT}/spikes/p07/reference.c" -o "${WORK}/p07-reference"
  cc -std=gnu11 -O2 -Wall -Wextra -Werror -DP07_BYTE=0x43 "${ROOT}/spikes/p07/reference.c" -o "${WORK}/p07-other"
  want="$(timeout 20 "${WORK}/p07-reference")"
  other="$(timeout 20 "${WORK}/p07-other")"
  expect "the reference writes 0x42 and halts" "exit=io_out port=233 width=1 count=1 data=66 exit=hlt teardown=ok" "$(tail -n 3 <<< "${want}" | paste -sd' ' -)"
  for profile in dev release; do
    good=0
    for ((i = 0; i < EXAMPLE_RUNS; i++)); do
      if [[ "$(timeout 20 "${WORK}/hello-${profile}" trace 2>&1 || true)" == "${want}" ]]; then good=$((good + 1)); fi
    done
    expect "${profile}: trace matches the P07 C reference, ${EXAMPLE_RUNS} runs" "${EXAMPLE_RUNS}" "${good}"
  done
  got="$(timeout 20 "${WORK}/hello-release" trace 2>&1 || true)"
  if [[ "${got}" == "${other}" ]]; then bad "control: a reference with another byte also matches"; else ok "control: a reference with another byte does not match"; fi

  for profile in dev release; do
    status=0
    out="$(timeout "${LIMIT}" "${WORK}/hello-${profile}" cycles 2>&1)" || status=$?
    expect "${profile}: 1,000 machines, exit status" "0" "${status}"
    expect "${profile}: no failed cycle" "1000 0" "$(field "${out}" cycles) $(field "${out}" bad)"
    expect "${profile}: every worker joined" "500" "$(field "${out}" workers_joined)"
    expect "${profile}: no signal left pending" "0" "$(field "${out}" leftover_signals)"
    expect "${profile}: no descriptor or mapping growth" "0 0" "$(field "${out}" fd_growth) $(field "${out}" map_growth)"
  done
  note "== example: one guest paused and resumed 100 times"
  for profile in dev release; do
    status=0
    out="$(timeout "${LIMIT}" "${WORK}/hello-${profile}" pauses 2>&1)" || status=$?
    expect "${profile}: paused session, exit status" "0" "${status}"
    expect "${profile}: every pause was acknowledged" "100 100" "$(field "${out}" pauses) $(field "${out}" paused)"
    expect "${profile}: the guest did not run during any pause" "0" "$(field "${out}" ran_while_paused)"
    expect "${profile}: the guest went on after every resume" "100" "$(field "${out}" resumed)"
    expect "${profile}: the session ended as stopped, torn down cleanly" "stopped_clean" "$(field "${out}" session)"
    expect "${profile}: no signal left pending after the paused session" "0" "$(field "${out}" leftover_signals)"
  done
}

run_board() {
  local dir profile
  note "== board example"
  dir="$(stage board)"
  for profile in dev release; do
    if (cd "${dir}" && blood --db "${dir}.db" build board_plan.main "--${profile}" -o "${WORK}/board-${profile}" > "${WORK}/board-${profile}.log" 2>&1); then
      expect "${profile}: the plan is the expected one" "$(cat "${ROOT}/examples/board_plan/expected.txt")" "$(timeout 20 "${WORK}/board-${profile}" 2>&1 || true)"
    else
      bad "${profile}: build failed"
      sed 's/^/        /' "${WORK}/board-${profile}.log" | head -n 20
    fi
  done
}

run_loader() {
  local dir profile kernel
  note "== loader example: the load of the pinned kernel is planned"
  if ! kernel="$("${ROOT}/tools/guest-kernel/fetch.sh")"; then
    bad "the pinned kernel could not be fetched"
    return
  fi
  head -c 4194304 "${kernel}" > "${WORK}/short-kernel"
  dir="$(stage loader)"
  for profile in dev release; do
    if (cd "${dir}" && blood --db "${dir}.db" build load_kernel.main "--${profile}" -o "${WORK}/loader-${profile}" > "${WORK}/loader-${profile}.log" 2>&1); then
      expect "${profile}: the plan is the expected one" "$(cat "${ROOT}/examples/load_kernel/expected.txt")" "$(timeout 20 "${WORK}/loader-${profile}" "${kernel}" 2>&1 || true)"
      # Control: a kernel cut to 4 MiB ends inside its first segment.
      expect "${profile}: a kernel cut short is refused" "refused=Why.ReadKernelImage" "$(timeout 20 "${WORK}/loader-${profile}" "${WORK}/short-kernel" 2>&1 || true)"
    else
      bad "${profile}: build failed"
      sed 's/^/        /' "${WORK}/loader-${profile}.log" | head -n 20
    fi
  done
}

run_serial() {
  local dir profile
  note "== serial example: a guest echoes text through the serial port"
  if [[ "${HAVE_KVM}" -eq 0 ]]; then
    note "  skip  no usable /dev/kvm"
    return
  fi
  dir="$(stage serial)"
  for profile in dev release; do
    if (cd "${dir}" && blood --db "${dir}.db" build serial_guest.main "--${profile}" -o "${WORK}/serial-${profile}" > "${WORK}/serial-${profile}.log" 2>&1); then
      expect "${profile}: the transcript is the expected one" "$(cat "${ROOT}/examples/serial_guest/expected.txt")" "$(timeout 20 "${WORK}/serial-${profile}" 2>&1 || true)"
    else
      bad "${profile}: build failed"
      sed 's/^/        /' "${WORK}/serial-${profile}.log" | head -n 20
    fi
  done
}

# Runs one stage and prints how long it took.
timed() {
  local start="${SECONDS}"
  "$@"
  note "  time  $1: $((SECONDS - start)) s"
}

main() {
  local stage
  for stage in run_tests run_bindgen run_depcheck run_refused run_defects run_kernel run_board run_loader run_serial run_example; do
    timed "${stage}"
  done
  note "  time  total: ${SECONDS} s"
  if [[ "${failures}" -eq 0 && "${HAVE_KVM}" -eq 0 ]]; then
    note "RESULT PKG PASS (no usable /dev/kvm: KVM tests left out)"
  elif [[ "${failures}" -eq 0 ]]; then
    note "RESULT PKG PASS"
  else
    note "RESULT PKG FAIL (${failures})"
    return 1
  fi
}

main "$@"
