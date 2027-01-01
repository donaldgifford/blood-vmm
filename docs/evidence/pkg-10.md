# PKG-10 • `linux_loader`

Recorded 2027-01-01. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record. It covers the Phase 3 task in [IMPL-0002](../impl/0002-delivery-roadmap.md) to build `linux_loader` with its own example.

```yaml
id: PKG-10
status: PASS
revision: 557d763
host: Linux 6.18.68 x86_64
compiler_and_flags: blood 0.0.29 (60aab0c7, store vintage 0a10e4f8), development and release profiles. gcc 16.2.0 for the oracle
header_manifest: null
commands: ["tests/run.sh"]
expected: "A package with no dependencies plans the load of an ELF kernel, builds a kernel command line and builds the page of boot parameters, as rust-vmm's linux-loader does, and its plan for the pinned kernel is the one the P14 reference boots with"
observed: "The example's plan for the pinned kernel named the entry point, the two segments and the end that readelf shows and that P14 boots with. The page of boot parameters matched, byte for byte, the page C builds from the kernel's header. 194 tests passed in both profiles, 30 of them new, 38 planted defects were each caught, and four misuse cases were refused by the compiler"
artifacts: ["pkg/linux_loader/", "examples/load_kernel/", "tests/conformance/boot_params/", "tests/refused/linux_loader/"]
platform_symbols: []
capabilities: []
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "linux_loader is pure Blood and depends on no other package. machine copies the pieces it names"
reviewer: pending
```

## What was built

| File | What it does |
| --- | --- |
| `elf.blood` | `plan` reads an ELF kernel held in memory and returns where each part goes |
| `cmdline.blood` | `Cmdline` builds a kernel command line inside a fixed capacity |
| `boot_params.blood` | `BootParams` builds the 4,096-byte page the kernel reads at boot |

The package calls nothing outside itself and the standard library's byte readers. It has no `ffi` block.

## It plans, and the caller copies

rust-vmm's loader takes guest memory and a file, and copies as it reads. This one takes the image as bytes and returns a `Plan`: the entry point, the end of the kernel in guest memory, whether there is a PVH entry point, and a list of pieces. A piece is an offset in the image, a length and a guest address.

- **Why.** The package then needs no `vm_memory`, and a test needs only bytes. [INV-0006](../investigation/0006-compare-bloodvm-with-blood-vmm.md) recommended this shape.
- **What it changes.** [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) listed `vm_memory` as this package's one dependency. The table there and `tests/allowed-deps.txt` now list none.
- **What the caller must do.** Copy each piece, and leave the rest of each segment zero. Fresh guest memory is zero. Upstream does not zero it either.
- **The image is read whole.** The pinned kernel is 28 MB. Nothing maps the file.

## Rules taken from upstream, and three added

The checks and their order are those of `linux-loader`'s ELF loader, read from its source on 2027-01-01: the magic number, byte order, program header size and offset, an entry point not below high memory, every program header present before any is used, and the PVH note search with its four-byte padding.

Three checks are added because a plan is not a read:

| Added check | Why |
| --- | --- |
| The image is 64-bit | Upstream reads a 64-bit header from any file |
| Every piece lies inside the image | Upstream finds out when the read fails |
| A piece is not longer in the file than in memory | `kernel_end` counts memory. A longer file would be copied past it |

The command line follows upstream's `Cmdline` rule for rule, and its tests are upstream's cases. One difference: only ASCII white space is trimmed from the ends of added text. Other white space is refused as not printable.

## The pinned kernel

`examples/load_kernel` prints the plan for a kernel image. For the pinned kernel:

| | Example | `readelf` | P14 |
| --- | --- | --- | --- |
| Entry point | `0x2355fa0` | `0x2355fa0` | `0x2355fa0` |
| First segment | `0x11b53a8` bytes from `0x200000` to `0x1000000` | The same | Loaded at `0x1000000` |
| Second segment | `0x369000` bytes from `0x1400000` to `0x2200000` | The same | Loaded at `0x2200000` |
| End | `0x2830000` | `0x2200000` plus a memory size of `0x630000` | `0x2830000` |
| PVH entry point | `0x2355b80` | Xen note 18 holds `80 5b 35 02` | Not used |

The gate compares the example's output with `examples/load_kernel/expected.txt` in both profiles. As a control it runs the example on the first 4 MiB of the kernel, which must be refused as `ReadKernelImage`.

## The page of boot parameters

`BootParams` keeps the page as bytes and writes each field at a fixed offset. `tests/conformance/boot_params` builds the same page in C, through `struct boot_params` of the kernel's `<asm/bootparam.h>`, and compares all 4,096 bytes:

- a page with defaults,
- the page P14's reference writes, with its command line, initial RAM disk and two memory ranges,
- a page with every field at its full width and all 128 memory ranges.

A page that differs in one byte is reported at that byte.

## Misuse the compiler refuses

| Case | Refused as |
| --- | --- |
| A command line built by hand, longer than its capacity | `privacy_violation` |
| A capacity raised after the fact | `sealed_field_write` |
| A page of boot parameters built by hand, of any length | `privacy_violation` |
| A memory range count written by hand | `sealed_field_write` |

## Not covered

- **Nothing is loaded or booted here.** No guest memory is written. `machine` does that next, and the Blood boot example is what will show the plan works end to end.
- **bzImage and PE images.** Only an uncompressed ELF kernel. This host's own kernel is a bzImage and is the second kernel the roadmap boots.
- **The PVH boot path.** The entry point is found and reported. Nothing enters a kernel through it.
- **Command line devices.** Upstream's `add_virtio_mmio_device` and `try_from` are not built. The first is for Phase 4.
- **Fields of the boot parameters a direct boot does not set,** such as the video and EDD tables.
- **Arm.** No FDT, no `Image` loader.
- **Hostile images at scale.** The refusals are tested case by case. Nothing fuzzes the parser.
