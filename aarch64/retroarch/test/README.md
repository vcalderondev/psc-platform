# AArch64 libretro validation

This matrix executes each ARM64 libretro core directly through the libretro API
in the ARM64 `psc-sim` container.  It complements `../smoke.sh`, which checks
that RetroArch itself loads a core and renders frames.  The hardware-rendered
core checks use surfaceless Mesa EGL/GLES 3 on llvmpipe.  They validate the
core code, ABI and save-state path, but do not measure or prove PowerVR
acceleration, controller input, menu behaviour or performance on Rockman.

## Fixtures

No ROM, firmware, BIOS or commercial game data is committed to this directory.
`generate-fixtures.py` recreates the owned fixtures byte for byte and verifies
every SHA-256 digest before the matrix runs.

| File | Origin | SHA-256 |
|---|---|---|
| `tiny.nes` | Original 16-byte iNES header and 16 KiB PRG NOP/JMP program | `a3b7f77fd2dc8bb90551c9225fe63b50870527a00e1265dd7100e01b7eff14a2` |
| `tiny.sfc` | Original 32 KiB LoROM NOP/JMP image with `LPSX A64` header | `e6517e72e94826f196e5fb848454ae1c3bea315b4bd24de27e3182d3e78866cd` |
| `tiny.md` | Original 64 KiB Genesis image with stack/reset vectors and NOP loop | `4fb93b66e4df936600e2d97a8036f2fde1f1c377c34252474abc4122cc190303` |
| `genesis-tone.md` | Original Genesis program that programs one PSG tone | `a72d805db1dc6821259bd2b3fc5b9008a4a931396f9ac91b4b989e0fc258b1fe` |
| `tiny.gb` | Original 32 KiB Game Boy image with Nintendo header logo, checksum and loop | `33ea650219c05163e9ab640768eaba4801de8fa8b06653fcf9fd28e62dbb4049` |
| `tiny.pce` | Original 8 KiB HuCard image with reset vector and JMP loop | `5729855af1778947f28dd6965e294eb7f4b9fd62f7ac682e8fba0e5e38c72ade` |
| `greenswap.gba` | LPSX's own compiled `lpsx-gba/tests/roms/greenswap.c` fixture | `2affc479510e625a2eeb087f6c3fb25969e8c3bc32e1490459196f23984607cc` |
| `psx-gpu-fill.exe` | Original generated MIPS program that animates a PSX GPU fill | `8de7bc0e8e35eea508b38c3ae51998d534dcdc4860afa7fdd93e9a7a36b2e622` |
| `smoke2.n64` | Original `lpsx-n64/tools/smoke-rom.py` program zero-padded to 2 MiB | `35ffb646c6445586267c0cd467eed4e21b1e070a4fa66e2220a9f59b0e50103e` |

Two third-party fixtures are downloaded or supplied separately:

* `gridlee.zip` comes from <https://www.mamedev.org/roms/gridlee/>.  MAMEDEV
  distributes Gridlee for free non-commercial use.  Fetching it requires
  `GRIDLEE_ACK_NONCOMMERCIAL=1`, or a verified local copy through
  `GRIDLEE_ZIP`.  Expected SHA-256:
  `df977ceba0ae1c8d0ecf489ae8423390ff5c7c76ce95f5ee6ba9bc892b18056e`.
* `EBOOT.PBP` is NinjaWeedle's MIT-licensed **PSP-Hello-World** at pinned
  commit `33f795d0bd9246b649547c6baa2b2aa4e97db278`.  A verified local copy can
  be supplied through `PSP_EBOOT`; otherwise `fetch` downloads that exact
  commit from GitHub.  Expected SHA-256:
  `6d41f95b4173b2dc0a0efdc567818a0f4d7f5e9162c560cbf1c779b1ad04157a`.

The PPSSPP asset archive comes from the AArch64 release output rather than a
test fixture.  `run-matrix.sh` extracts `share/retroarch/ppsspp-assets.tar.gz`
to `/tmp/system/PPSSPP` inside the container and verifies that
`PPSSPP/lang/en_US.ini` exists before starting any core.

## Run

The user-scaled output normally lives under the ignored
`aarch64/retroarch/test/out/` directory.  Generate the owned fixtures and fetch
or copy the two third-party files:

```sh
PSC_WORKSPACE=/path/to/lpsx-workspace \
  sh aarch64/retroarch/test/prepare-fixtures.sh
```

Then run the offline matrix against the release directory produced by
`aarch64/build.sh`:

```sh
sh aarch64/retroarch/test/run-matrix.sh
```

`AARCH64_RELEASE_DIR` can point directly at another `release/` directory, or
set `AARCH64_LIBRETRO_DIR`, `AARCH64_PPSSPP_ASSETS`, `AARCH64_FIXTURE_DIR` and
`AARCH64_RESULT_DIR` individually.  `PSC_SIM_IMAGE` overrides `psc-sim`.

The harness initializes the core, loads the fixture, runs 30 warm-up frames,
serializes state, runs 40 measured frames, restores that state and runs the
same 40 frames again.  It reports the FNV-1a digest of framebuffer bytes after
each frame and the separate audio callback sample counts.  A pass requires
both framebuffer digests to match and the callback counts to match the policy
in `expected-results.tsv`.  Logs and artifact SHA-256 sums are written to
`aarch64/retroarch/test/out/results/`.

## Recorded matrix

Recorded on 2026-12-26 with the AArch64 release cores in `psc-sim`.  Mupen64
and PPSSPP ran on Mesa llvmpipe; the other eight used software framebuffers.

| Core | Fixture | State bytes | Video digest | Audio samples | Output |
|---|---|---:|---|---|---|
| FCEUmm | `tiny.nes` | 21,958 | `906160ac44798a6d` | 31,945 / 31,945 | 256x240 XRGB8888 |
| Snes9x | `tiny.sfc` | 823,407 | `27a81c693f9d8a6d` | 21,325 / 21,325 | 256x224 RGB565 |
| Genesis Plus GX | `tiny.md` | 1,036,288 | `866381bed8698a6d` | 29,438 / 29,438 | 256x192 RGB565 |
| Genesis Plus GX | `genesis-tone.md` | 1,036,288 | `866381bed8698a6d` | 29,438 / 29,438 | 256x192 RGB565 |
| Gambatte | `tiny.gb` | 26,882 | `a13db4e3a488959d` | 21,945 / 21,945 | 160x144 RGB565 |
| gpSP | `greenswap.gba` | 425,984 | `b77a9ae5f9c3ca6d` | 43,890 / 43,890 | 240x160 RGB565 |
| Beetle PCE Fast | `tiny.pce` | 80,586 | `a69559bc4179366d` | 29,373 / 29,373 | 256x243 RGB565 |
| FinalBurn Neo | `gridlee.zip` | 36,773 | `7a7e24e4cd3cba62` | 32,000 / 32,000 | 256x240 RGB565 |
| PCSX-ReARMed | `psx-gpu-fill.exe` | 4,456,448 | `64f8304da2c5da6d` | 29,402 / 29,402 | 640x480 RGB565 |
| Mupen64Plus-Next | `smoke2.n64` | 16,793,412 | `42804f297df0368d` | 0 / 0 | 640x480 GLES3 RGBA |
| PPSSPP | `EBOOT.PBP` | 75,497,472 | `4e6ca18d4ead8a6d` | 30,144 / 30,144 | 640x480 GLES3 RGBA |

The libretro pixel-format enum is `0RGB1555 = 0`, `XRGB8888 = 1`, and
`RGB565 = 2`; the software framebuffer digest therefore hashes two bytes per
pixel for formats 0 and 2 and four bytes for format 1.  The harness rejects a
framebuffer whose visible row exceeds its reported pitch.
The Genesis Plus GX cases also compare PCM and the exact sample
count for each replayed frame. The PSG fixture exercises non-silent
output with the low-pass filter enabled.

## PPSSPP shared memory

PPSSPP backs PSP-2000 RAM and VRAM with a POSIX shared-memory file.  Docker's
default 64 MiB `/dev/shm` can let the mapping be sized but raises `SIGBUS`
while serialization reads it.  `run-matrix.sh` passes `--shm-size=256m`; with
that allocation the ARM64 core completes the 75,497,472-byte state replay and
tears down cleanly.
