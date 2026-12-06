# arduino-due/blinky

A bare-metal Zig blinky for the [Arduino Due](https://docs.arduino.cc/hardware/due/)
(Atmel SAM3X8E, Cortex-M3). Toggles an **externally wired LED** on `PD1` / digital pin 26 at 1 Hz.

The firmware is small on purpose — 544 bytes — and for most of this project's life the point was the
toolchain: building and flashing go entirely through Dagger modules, with no host-installed Zig and
no host-installed flashing tool. That is still true. What is no longer true is that the firmware is
*trivial*: it now holds state about the world that it checks, and can be wrong about.

The schematic defines a **current-feedback path**, and the firmware now uses it: every commanded
transition is checked against the sense before the loop moves on, so an unplugged or reversed `D1`
is something the board can notice rather than something only a human could.

![Wiring schematic](hardware/due-blinky.svg)

Editable KiCad source is in [`hardware/`](hardware/). Regenerate the SVG **from the repository
root** — no host KiCad, the same way nothing else here needs a host toolchain:

```sh
dagger call kicad project --source=./arduino-due/blinky/hardware \
  sch svg export --path=./arduino-due/blinky/hardware
```

`kicad` is a module pinned by commit SHA in the workspace's [`dagger.toml`](../../dagger.toml) like
every other, so the command carries no module ref and no SHA of its own. `sch svg` plots one file
per sheet; this design is a single sheet, so the export drops `due-blinky.svg` back into
`hardware/` and leaves the rest of the directory alone. `dagger call kicad version` reports which
KiCad the pin ships — 10.0.4 at the moment, against a sheet still written in the 9.0 file format,
which it reads unchanged.

The same toolchain reaches the rest of `kicad-cli` — `sch pdf`, `sch bom`, `sch netlist`, and
`sch erc` for the Electrical Rule Check:

```sh
dagger call kicad project --source=./arduino-due/blinky/hardware sch erc
```

That passes today. It defaults to `--severity=error`, and the sheet has none; `--severity=all`
surfaces 11 warnings, all of them expected — nine `lib_symbol_issues` because the symbols are
embedded in the sheet rather than in a configured library, and two `isolated_pin_label` for
`PB26_D22` and `PD1_D26`, which are labels on single-pin nets because those wires leave to a board
header that is deliberately not drawn as a symbol. ERC is not wired into CI.

## Why not the on-board LED

The obvious choice is D13's on-board LED, and it is the wrong one.

An on-board LED blinking is weak evidence that this firmware is doing anything. Bootloader activity
or a **watchdog reset loop** makes the board blink by itself — and that is not hypothetical here.
The SAM3X8E watchdog is enabled out of reset with a ~16 s timeout; if it is not disabled the board
resets every few seconds, which on D13 looks *exactly* like a working blink. The headline test would
pass in precisely the case it is supposed to catch.

`PD1` / `D26` has no on-board LED, no boot-time role, and no peripheral alternate function in
[Arduino's variant table](https://github.com/arduino/ArduinoCore-sam/blob/master/variants/arduino_due_x/variant.cpp).
A steady 1 Hz there can only be this code.

`PB26` / `D22` clears exactly the same three tests — it is where the blink LED was first drawn — and
it now carries `D2`, the fault lamp. The schematic justifies all three pins side by side, which is
what makes the two LED jumpers interchangeable.

## Hardware

The [schematic](hardware/due-blinky.kicad_sch) is the source of truth for every value below. It also
carries the derivations, the rejected alternatives, and the datasheet citations behind them.

[`hardware/BOM.md`](hardware/BOM.md) is where to **buy** them — a sourced part per reference
designator, plus the checks to run on arrival. Worth reading before ordering the LEDs: their forward
voltage is the only assumption on the sheet not backed by a datasheet of record, and a high-`Vf`
green would leave `D2` dark in precisely the situation it exists to report.

**Required**

| Item | Notes |
|---|---|
| Arduino Due | Any revision |
| USB cable | Into the **Programming** port (the one nearer the DC jack) |
| `D1` — LED | The blink indicator, on **`D26`**. Any colour; red assumed for the resistor sizing below |
| `R1` — 560 Ω | **Changed from 1 kΩ.** Not ceiling-bound — see the note below |
| `Q1` — 2N3904 NPN | The sense element. BC547 or 2N2222 work too — but **a BC547's TO-92 pinout is reversed** |
| `R2` — 10 kΩ | `Q1`'s base bleed |
| `R3` — 10 kΩ | `Q1`'s collector pull-up to `+3V3` |
| `D2` — LED | The fault lamp, on **`D22`**. **Any colour except `D1`'s** — green assumed below |
| `R4` — 1 kΩ | `D2`'s limit resistor. **Never below 470 Ω** — see the note below |
| Breadboard + 5 jumpers | `D22`, `D24`, `D26`, `+3V3`, `GND` |

**Wiring — the `D22`–`D53` header, even-numbered (LHS) row** (Due datasheet §6.2.4):

```
  position  1  =  +5V     <-- DANGER: directly beside D22
  position  2  =  D22     ----> R4 (1 kΩ)  ----> D2 anode   (FAULT LAMP)
  position  3  =  D24     <---- sense, from Q1's collector
  position  4  =  D26     ----> R1 (560 Ω) ----> D1 anode   (BLINK LED)
     ...
  position 18  =  GND     <---- the breadboard ground rail
```

**…and the 24-pin power header** (Due datasheet §6.2.1):

```
  position  4  =  +3V3    ----> R3 (10 kΩ) ----> Q1 collector
  position  5  =  +5V     <-- DANGER: directly beside +3V3
```

> **Two places to miscount now, not one.** On the `D22` row the three jumpers are a *contiguous run*
> starting at position 2, so one slip toward position 1 does not move a single wire onto +5 V — it
> moves **all three**, and `D22`'s lands there. Confirm position 1 *is* +5 V with a meter, then fill
> 2, 3 and 4 in order without recounting. And on the power header **`+3V3` and `+5V` are adjacent**
> (pins 4 and 5) — that is the wire that did not exist before, and the one most likely to go one
> hole over. The I/O pins tolerate 3.3 V and 5 V damages the board: count twice, and confirm GND
> with a continuity check, before applying power.

> **The run does not read in the obvious order, and that is not a miscount.** Position 2 is the
> **fault lamp** and position 4 is the **blink LED** — the reverse of "load first", and the reverse
> of the schematic's first revision. Wire from the table above, not from the assumption that the
> first jumper in the run drives the LED you are watching. Getting this pair backwards damages
> nothing; the board simply blinks the fault lamp, which looks like a working blink in the wrong
> colour and is easy to miss.

> **`R1` is 560 Ω, and the `−3 mA` ceiling now applies to `R4` instead.** `PB26` is in the SAM3X
> datasheet's **Group 2** (`PB[25–31]`, table 45-2 note 3), whose source limit is `IOH = −3 mA` at
> `VOH = VDDIO − 0.4 V` — not the −15 mA of Group 1, and not the flat 8 mA Arduino's own datasheet
> quotes for an I/O pin. `PB26` now drives `D2`, so that is the branch with the hard lower bound:
> **keep `R4` ≥ 470 Ω.**
>
> `D1` sits on `PD1`, which is **Group 1** at −15 mA (note 2, `PD[0–30]`). `Q1`'s base-emitter
> junction takes ~0.7 V out of the same 3.3 V, so leaving `R1` at 1 kΩ would drop `D1` to ~0.65 mA;
> 560 Ω puts it back to **1.16 mA nominal, 1.88 mA worst case — 13 % of `PD1`'s ceiling.** 470 Ω,
> 330 Ω and even 220 Ω are all legal there now. 560 Ω is kept because it is what is built and what
> every figure on the sheet is derived at — not because anything forbids going lower.

**Optional — a debug probe.** Not needed to flash. Needed for breakpoints, memory inspection and
GDB, none of which SAM-BA can do. Any 3.3 V probe-rs-supported SWD probe works: CMSIS-DAP,
J-Link, ST-Link. **3.3 V only — a 5 V probe will damage the board.** The schematic documents the
header wiring, including the trap that Arduino numbers that connector from the opposite end to the
ARM Cortex Debug standard (`Arduino pin N == Cortex pin (11 − N)`).

## The feedback path — making the LED answer back

Driving the pin is not evidence that the load changed state. Reading the *register* back
(`PIO_ODSR`) proves only that the write landed; reading the *pad* back (`PIO_PDSR`) proves only that
the pin is at the commanded level. **An open circuit is invisible to both** — pull the jumper out of
`D26`, or fit `D1` backwards, and the pad still reads exactly what the driver put there, because the
pad's level is set by the driver and not by the load. Both checks are nearly free and belong in the
firmware as corroboration; neither one is feedback.

So the diagram closes the loop in hardware. `D1`'s return current develops a base drive across `R2`;
`Q1` saturates; its collector — held up by `R3` — is dragged down to `VCE(sat)`. The sense input on
`PA15` / `D24` is therefore **active low: 0 while `D1` conducts, 1 while it does not**, which is the
polarity [`hal.mmio.LevelInput`](../../lib/hal)'s `active_low` option already exists for.

A plain logic tap on `D1` cannot do this job, and that is arithmetic rather than a component choice.
The only informative node in `D1`'s branch is its return, and while lit that node sits at most at
`VOH − Vf ≤ 3.30 − 1.60 = 1.70 V` — **0.61 V short of `VIH`** (`0.7 × VDDIO = 2.31 V`, table 45-2),
so it lands inside the forbidden band. A 3.3 V rail cannot carry an LED's forward drop *and* a valid
logic swing at the same time; gain is mandatory. `Q1`'s collector, by contrast, swings 3.10 V of the
3.3 V rail: ≤ 0.20 V lit against a 0.99 V `VIL`, and 3.30 V dark against a 2.31 V `VIH`.

**`D2` exists because `D1` is the board's only output.** If the sense reports "the load did not
light" and the [fault response policy](fault-response-policy.md) halts, the fault would be reported
*through the failed load* — a halted board and a dead board would look identical. `D2` gives that
report a channel that shares nothing with `D1`, `R1`, `R2`, `R3` or `Q1`. It only ever asserts
**fault**, never health, and every way it can fail lands on *dark*: you can lose the alarm, you can
never gain a false one. That is why it does not contradict the policy's rejection of a second
indicator, which was aimed at indicators that claim things are working.

**This is now in the firmware.** [`src/blink.zig`](src/blink.zig) samples the sense input, decides
what a disagreement means, and drives `D2` — see "The loop no longer assumes it worked" below, and
the [fault response policy](fault-response-policy.md) for the mismatch decision and its reasoning.

## Build

No host Zig toolchain. The version is pinned by `minimum_zig_version` in `build.zig.zon`, which the
module reads. Run these — and every `dagger` command in this document — **from the repository
root**: every toolchain comes from a module the workspace pins in
[`dagger.toml`](../../dagger.toml), beside the [`ci`](../../ci) module, so no command here carries a
module ref or a commit SHA of its own. These are the same commands CI runs, and they need the Dagger
CLI version CI pins — `DAGGER_VERSION` in [`ci.yaml`](../../.github/workflows/ci.yaml), a v1 beta.
An older CLI fails to load the workspace at all.

```sh
# Format check (check-only; never rewrites)
dagger call zig fmt --source=./arduino-due/blinky

# Build, and export both artifacts: the ELF, and the raw image bossac wants
dagger call artifacts --source=. --pkg=arduino-due/blinky --elf=bin/blinky.elf \
  export --path=./artifacts

# Footprint
dagger call zig size --input=./artifacts/blinky.elf flash

# Host tests: the blink logic, built for this machine against lib/hal's fakes
dagger call host-test --source=.
```

`artifacts` takes the repository root plus `--pkg` rather than this directory alone, because the
firmware depends on [`lib/hal`](../../lib/hal) through `build.zig.zon` (`.path = "../../lib/hal"`),
and a build handed only `arduino-due/blinky` cannot see it. The `ci` module mounts the package and
exactly the local packages it depends on, nothing else — see [`ci/zigpackage.go`](../../ci/zigpackage.go).

The image is 544 bytes, with `.data` empty and 16 bytes of `.bss` — the state the loop holds about
the load. That figure, the 256 KB flash and 64 KB SRAM0
ceilings, the 24-bit SysTick counter, and the per-pin current limit below are all collected in this
project's [resource budget](resource-budget.md), completed from the repo-wide
[template](../../docs/resource-budget.md) — flash is the scarcest of them, since a `Debug` build
overflows it while everything else sits orders of magnitude under its ceiling.

> **Never pass `--target`.** The target is fixed hardware and is hardcoded in `build.zig`, which
> therefore does not call `standardTargetOptions`. The module would turn `--target` into
> `-Dtarget=`, and `zig build` rejects it as an unknown option. `--optimize` *is* supported and
> defaults to `ReleaseSmall`; a `Debug` build overflows the 256 KB flash region by ~35 KB once Zig
> links in its panic and formatting machinery.

## Flash

Two routes. Neither locks out the other: SAM-BA is burned into the SAM3X's ROM at the factory and
uses no flash space, so it can never be erased.

### ⚠ The bossac version decides whether the board boots

**Do not use Debian's `bossa-cli` (1.9.1).**
[BOSSA issue #125](https://github.com/shumatech/BOSSA/issues/125), still open, reports that versions
after 1.7 flash the Due and verify successfully while leaving it unable to run any code — *"LEDs etc
in default state"*.

This was hit here, on this board. bossac 1.9.1 reported a clean write, a clean verify, and
`Boot Flash: true`, and the firmware never executed. Every one of those signals was true and none
meant the board worked.

| Version | Verdict |
|---|---|
| 1.9.1 (Debian `bossa-cli`) | Flashes and verifies cleanly, board never boots |
| 1.6.1-arduino (Arduino's SAM core pin) | SIGFPE enumerating lock regions under `--info` |
| **1.7.0** | **Works — confirmed on hardware** |

Get 1.7.0 from Arduino's tool distribution:

```sh
curl -sSLO https://downloads.arduino.cc/tools/bossac-1.7.0-x86_64-linux-gnu.tar.gz
# sha256: 9475c0c8596c1ba12dcbce60e48fef7559087fa8eccbea7bab732113f3c181ee
tar xzf bossac-1.7.0-x86_64-linux-gnu.tar.gz
```

1.7.0 predates `--arduino-erase`, so the 1200-baud touch is issued by hand, and it spells the USB
flag `--force_usb_port=true/false` with a required argument rather than 1.9.x's optional-argument
`--usb-port[=BOOL]`.

### Flashing it, in practice

Dagger cannot pass a USB device into a container (see
[`daggerverse/bossac`](../../daggerverse/bossac) for the details), but **podman can**, and bossac
still never touches the host:

```sh
sudo podman run --rm --device /dev/ttyACM0 \
  -v "$PWD/bossac:/usr/local/bin/bossac:ro,Z" \
  -v "$PWD/artifacts/blinky.bin:/fw/firmware.bin:ro,Z" \
  debian:bookworm-slim sh -c '
    stty -F /dev/ttyACM0 raw ispeed 1200 ospeed 1200 cs8 -cstopb ignpar eol 255 eof 255
    sleep 2
    bossac --port=ttyACM0 --force_usb_port=false --erase --write --verify --boot=1 --reset /fw/firmware.bin'
```

`dagger call bossac sam-ba … plan` renders exactly this command.

### Without a probe — bossac over the Programming port (Dagger path, currently blocked)

Uses this repo's [`daggerverse/bossac`](../../daggerverse/bossac) module. bossac runs in a
container, never on your machine.

> **bossac does not require USB/IP.** If you have used bossac before, you ran it against
> `/dev/ttyACM0` directly and needed none of this. USB/IP is the cost of running it *in a
> container*: Dagger has no device passthrough, and a serial port is not a unix socket, so there is
> no lighter way to hand the board to a containerized process. If that trade is not worth it to you,
> `bossac --port=ttyACM0 --usb-port=0 --arduino-erase --erase --write --verify --boot=1 --reset
> artifacts/blinky.bin` on the host does the same job — the build above stays hermetic either way.

So **host-side setup is required**: `usbip-utils`, the `usbip-host` and `vhci-hcd` kernel modules,
and a privileged Dagger engine. It is a one-time cost, and it is the same plumbing the probe path
needs later, so it is not throwaway work.

(Worth noting the asymmetry with probe-rs: that tool speaks *raw USB*, so USB/IP is genuinely its
only in-container option. SAM-BA is a byte stream, so bossac is not fundamentally stuck the same
way — what rules out a lighter socket bridge is that the 1200-baud touch does not survive one,
leaving you pressing ERASE and RESET by hand before every flash.)

```sh
# 1. On the machine holding the board, as root:
sudo dnf install -y usbip                     # or apt install usbip
sudo modprobe usbip-host vhci-hcd
sudo usbip list -l                            # find the busid for 2341:003d
sudo usbipd -D
sudo usbip bind --busid 3-1                   # substitute your busid

# 2. Confirm the board is reachable (writes nothing):
dagger call bossac sam-ba \
  --firmware=./artifacts/blinky.bin --usbip=10.88.0.1:3240 --busid=3-1 \
  info output

# 3. Flash:
dagger call bossac sam-ba \
  --firmware=./artifacts/blinky.bin --usbip=10.88.0.1:3240 --busid=3-1 \
  run exit-code
```

- `--usbip` must be an address the **engine** can route to. `127.0.0.1` inside the container is the
  container. On Linux use the container bridge gateway — `10.88.0.1` for podman, `172.17.0.1` for
  Docker; check with `docker network inspect bridge`.
- `usbip bind` takes the device away from the host: `/dev/ttyACM0` disappears locally while it is
  exported. `sudo usbip unbind --busid <id>` gives it back.
- **Check `exit-code`, not just whether `dagger` succeeded.** A bossac failure is reported as a
  non-zero exit code with no CLI error. A timeout is `124`.
- The module passes `--arduino-erase`, which is bossac's own 1200-baud touch: it makes the
  ATmega16U2 pulse ERASE and RESET, dropping the chip into SAM-BA.

### With a probe — probe-rs over SWD

Per the story's original toolchain, using
[`z5labs/devex//daggerverse/flash`](https://github.com/z5labs/devex/tree/main/daggerverse/flash).
**Untested here — no probe on hand.**

`flash` is installed as a module in [`dagger.toml`](../../dagger.toml), pinned to a commit like
every other, so these commands carry no module ref and no SHA either — even though nothing in CI
runs them. A tool used only from a developer's machine is exactly the one that would otherwise
float, and it is pinned here for the same reason the build toolchain is: an upstream change should
break with a commit in this repo to point at.

```sh
dagger call flash bridge-command --busid 3-1

dagger call flash probe-rs --firmware=./artifacts/blinky.elf --chip=ATSAM3X8E \
  --usbip=10.88.0.1:3240 --busid=3-1 plan

dagger call flash probe-rs --firmware=./artifacts/blinky.elf --chip=ATSAM3X8E \
  --usbip=10.88.0.1:3240 --busid=3-1 run exit-code

# verify chains off probe-rs, not off run -- one command cannot do both
dagger call flash probe-rs --firmware=./artifacts/blinky.elf --chip=ATSAM3X8E \
  --usbip=10.88.0.1:3240 --busid=3-1 verify output
```

`ATSAM3X8E` is in probe-rs's registry, confirmed via `dagger call flash chip-info --chip=ATSAM3X8E`.
Note its memory map is narrower than Arduino's linker script assumes — see `link.ld`.

## How it works

| File | Role |
|---|---|
| `link.ld` | SAM3X8E memory map; puts `.isr_vector` first in flash bank 0 |
| `src/start.zig` | Vector table, reset handler, `.data`/`.bss` init, `VTOR` |
| `src/main.zig` | Bring-up — watchdog, PIOA/B/D, SysTick — then the poll loop and the halt |
| `src/blink.zig` | The verified blink, as a non-blocking state machine written against [`lib/hal`](../../lib/hal); and its host tests |
| `src/board.zig` | The schematic's pin facts as data, and which `lib/hal` backend each line binds to — memory-mapped on the board, a fake on the host |
| `src/sam3x8e.zig` | The register addresses, from the Atmel CMSIS headers |
| `build.zig` | Hardcoded `thumb-freestanding-eabi` / `cortex_m3` for the firmware; the host `test` step |
| `target.json` | The board's memory map and boot convention, for the CI image checker |

`target.json` is the config for the reusable image checker (`dagger call image-check`
in the `ci` module): it mirrors `link.ld`'s `MEMORY` block and names the boot-vector
convention (`cortex-m`), so CI can assert the built image is well-formed for this
board — boot vectors sane, image inside flash, sections in the right regions —
without any board-specific logic in the workflow. A new board is onboarded by adding
its own `target.json`, not by editing the checker.

Order matters in `main()`:

1. **Disable the watchdog first.** `WDT_MR` is write-once and the watchdog is enabled out of reset.
2. **Clock PIOA, PIOB and PIOD** via `PMC_PCER0` (IDs 11, 12, 14). PIO register writes are silently
   dropped while the peripheral clock is gated — a wrong order here fails silently, not loudly.
   Three controllers now, not one: the load, the sense input and the fault lamp each live on a
   different one.
3. Claim `PD1` and drive it out (`PIO_PER`, `PIO_OER`) at `PIOD` base `0x400E1400`.
4. Claim `PB26` for `D2` — **driven low before the output driver is enabled**, so a board coming up
   cannot flash a fault it has not detected.
5. Claim `PA15` for the sense and explicitly disable its output driver (`PIO_ODR`). Its internal
   pull-up is left in the enabled state it powers up in; `R3` also pulls the node up, so nothing
   here depends on it either way.
6. **SysTick as a free-running clock:** reload at its full 24 bits (`0xFF_FFFF`), clocked from
   `MCK`, interrupt left disabled.

That is all bring-up, and all of it is direct register pokes. It happens once, it is entirely
chip-specific, and it is on the far side of [`lib/hal`](../../lib/hal)'s seam by design. After it,
`main()` binds `blink.Blinker(board)` and calls its `step()` in a loop until it reports a fault,
then halts.

### On the seam

Everything that happens after bring-up goes through `lib/hal`: driving `D1` and `D2`, reading
them back, sampling the sense, reading the clock. `src/blink.zig` names no register and no pin;
`src/board.zig` binds each line to its memory-mapped backend at the address the schematic and the
CMSIS headers fix, and it is where the schematic's facts finally sit *as data* (`.mask`,
`.active_low`) rather than as an open-coded `1 << 26`.

The same source builds for the host, with `board.zig` choosing `lib/hal`'s fakes by
`builtin.os.tag`, and there the loop is a host test: `dagger call host-test --source=.` runs it with
no board, on a machine that is not even an ARM. On the board the seam costs **0 bytes** — 544 B
with it, 544 B for the same algorithm written as register pokes — measured in the
[resource budget](resource-budget.md) §1, along with the 4 bytes it cost before one comparison
was rewritten.

## The loop no longer assumes it worked

Every commanded transition is checked before the firmware moves on, climbing the schematic's
**ladder of what "verify" can mean**, cheapest rung first:

| | check | catches | cost |
|---|---|---|---|
| Rung 1 | `PIO_ODSR` readback | the output register took the write — i.e. **the PIO is actually clocked** | one register read |
| Rung 2 | `PIO_PDSR` readback | the pad reached the commanded level | one register read |
| Rung 3 | the **current sense** on `PA15` | the circuit closed and `D1` actually conducted | the feedback path |

Rungs 1 and 2 are nearly free and **genuinely insufficient** — an open circuit is invisible to both,
because the pad's level is set by the driver, not by the load. They are in there anyway because
rung 1 is the one check that catches the silent no-op this codebase keeps warning about. Only rung 3
can tell a lit LED from an unplugged one.

Between commanding and judging there is a **bounded 1 ms settle window**, a deadline on SysTick and
on nothing else. "Spin until the sense agrees" would hang on exactly the failure being detected. The
window's floor (~3 µs, from `R3`‖pull-up against breadboard capacitance) and ceiling (the 500 ms
half period) are derived in the [resource budget](resource-budget.md) §3 and guarded by `comptime`
assertions. Then three samples, spaced 1 µs apart, must agree unanimously.

The firmware holds **16 bytes of state it could be wrong about** — what it commanded, what it last
sensed, when the last settle window opened, and a running score over disagreeing transitions.

That last one is not a consecutive-mismatch counter, and the reason is a trap worth knowing: **a
dead load disagrees only on the *on* transitions and agrees on every *off* one**, since "not
conducting" is the correct answer for an LED told to be dark. Consecutive mismatches therefore never
exceed one, and the obvious threshold can never fire. So the score integrates instead — a
disagreement adds 2, an agreement subtracts 1 saturating at zero, and 4 trips. A dead load faults in
about **2.5 s**; a one-off glitch decays and is forgotten. Full reasoning in the
[fault response policy](fault-response-policy.md), field 5.

What happens on a fault is field 3: drive the load to its safe state, light `D2`, halt.

None of this touches the blink cadence. The loop never blocks: every wait is a deadline checked
on the next `step()`. The half period is scheduled from the previous one's start, advanced by
exactly 500 ms each time and never re-read from the clock, so the ~1 ms of verification does not
accumulate.

**On the clock:** no PLL is brought up, so `MCK` is still the 4 MHz reset-default RC oscillator.
(Arduino's `SystemInit()` climbs to 84 MHz; this deliberately does not.) 500 ms is then 2,000,000
ticks. SysTick counts them as a free-running 24-bit clock that wraps every ~4.2 s, and a deadline
is measurable up to half of that, 2.1 s, which `lib/hal` checks at `comptime`. At 84 MHz 500 ms
would not fit, and would need a slower clock or a software divider. Accuracy is the RC oscillator's
few percent: fine for a blink, not a time reference.

## Verifying it worked

The LED should blink at 1 Hz — 500 ms on, 500 ms off — **and keep doing so after a power cycle**.
The power-cycle case is the one that matters: it proves the image is persistent and the watchdog is
genuinely disabled, rather than the board resetting in a loop.

If it does not blink at all, that is also informative — both the fault handler and the panic handler
halt rather than reset, so a fault stops the LED dead instead of producing a blink-like pattern. Why
*halt* and not *reset* or *drive-to-safe-state* — the choice every project must make deliberately,
because a device's safe failure state depends on what it controls — is written up in this project's
[fault response policy](fault-response-policy.md), completed from the repo-wide
[template](../../docs/fault-response-policy.md).

**Blinking on `D26`, and `D22` dark.** If the LED on `D22` is the one blinking, the two LED jumpers
are on each other's pins — swap them rather than changing the firmware, since the schematic, the
current derivation and `src/board.zig` all agree that `D26` drives the load.

### What the two LEDs mean

| `D1` (`D26`, red) | `D2` (`D22`, green) | means |
|---|---|---|
| blinking 1 Hz | dark | running, and **every transition verified against the sense** |
| **dark** | **solid** | a load-verification mismatch was detected, and the board halted — **latched; RESET to resume** |
| frozen or dark | dark | a trapped fault (panic / CPU exception), or the board never ran |

A blinking `D1` now means more than it used to. It is no longer "a pin is toggling" — it is "a pin
toggled *and the current sense agreed, within 1 ms, three samples running, every time*". That is
the difference this story exists to make.

### Fault injection, by hand — the test this is all for

A verification path that has never been shown to fire is not a verification path. With the board
running, do this:

1. **Pull `D1`'s jumper** (or lift the LED out of the breadboard). Within about **2.5 seconds** the
   red LED goes dark and **the green `D2` comes on solid, and stays on**. The board has stopped.
   That is the firmware noticing an open circuit that a `PIO_PDSR` readback cannot see, because the
   pad still sits at exactly the level the driver put there.
2. **Reconnecting `D1` does *not* clear it.** Red stays dark, green stays solid. This is not a bug
   and not a missed recovery — the fault response is a **halt** (see
   [fault response policy](fault-response-policy.md), field 3), so nothing is still running to
   notice the load came back. **Press RESET, or power-cycle, to resume.**

   The latch is the point. A board that recovered silently would erase its own evidence: an
   intermittent jumper would give a green flicker you would probably miss, followed by a happily
   blinking board that had in fact been lying about its load part of the time. Halting means the one
   thing you cannot do is fail to notice.
3. **Reset, then refit `D1` backwards.** Same outcome: a reversed LED does not conduct, `Q1` never
   saturates, and the sense reports "dark" while the firmware is commanding "lit".
4. **Refit it correctly and reset.** Back to a 1 Hz blink with `D2` dark.

This is genuine fault injection against real silicon, done with your fingers, and it is the cheapest
possible instance of what [#19](https://github.com/Zaba505/embedded/issues/19) builds in software.
It is also what proves `D2`'s own channel is alive — a fault lamp that has never been lit is
indistinguishable from a broken one, since every way it can fail lands on *dark*.

**If you would rather check the sense path with a meter:** with `D1` lit, the node at `Q1`'s
collector should read under 0.2 V; with `D1` dark, ~3.3 V.
