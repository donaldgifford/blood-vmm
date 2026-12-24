# P01 • Direct platform FFI and errno

Run `./run.sh`. It needs `blood` 0.0.21. `strace` is optional and adds a
trace of the real `ioctl` calls.

`fixture.c` exports `fx_ioctl`, which has the same variadic prototype as libc
`ioctl` and records what it receives. `lib.blood` binds that one symbol once
per argument shape: no argument, machine word, const structure and writable
structure. `lib_tests.blood` checks each shape, a 64-bit value above 32 bits,
guard words around a writable structure, and errno. It then calls libc
`ioctl` on a pipe for `FIOCLEX`, `FIONREAD`, a bad descriptor and a request
the descriptor does not support.

Negative controls:

- Without `ioctl` in `ffi.symbols`, every test is refused.
- A wrong expected word fails exactly one test.
