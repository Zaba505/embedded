# Resource Budget — arduino-due/blinky

Completed from the [repo-wide template](../../docs/resource-budget.md).

**Target & provenance.** Arduino Due — Atmel **SAM3X8E**, ARM **Cortex-M3**. The ceilings below come
from the linker script [`link.ld`](link.ld) (which was itself checked against the probe-rs target
registry, `dagger call flash chip-info --chip=ATSAM3X8E`), the clock and SysTick facts in
[`src/board.zig`](src/board.zig), the timing constants in [`src/blink.zig`](src/blink.zig), and the
SAM3X datasheet for the electrical limits. The firmware is a
single externally-wired LED on `PD1` toggled at 1 Hz, and — new with this story — a closed loop that
verifies each transition against the current-sense feedback path before trusting it. Every resource
but flash still sits far under its ceiling; the sketch's real value here is documenting *why* — see
the [README](README.md).

## 1. Code footprint (flash / ROM)

| | Value | Source |
|---|---|---|
| Ceiling | **256 KB** (`0x00080000`–`0x000C0000`, flash bank 0) | [`link.ld`](link.ld) `rom` region; probe-rs registry |
| Budget | fit bank 0 **in `ReleaseSmall`** | [`build.zig`](build.zig) default optimize mode |
| Actual | **544 B** (`.text` = `0x220`; `.data` 0 B, `.bss` 16 B) | `size` verb / [README](README.md) |
| Headroom | **~255.5 KB** (~99.8%) | ceiling − actual |

**The baseline moved: 240 B → 540 B.** Closing the loop more than doubled the image, and that is
worth naming rather than waving through — it is what verification costs on a program this small.
The 300 B buys three PIO controllers brought up instead of one, the two cheap register-readback
rungs, the bounded settle window with its modular tick arithmetic, three spaced samples, the
mismatch integrator, and the fault path. Against a 256 KB ceiling it rounds to nothing; the figure
matters as a *ratio*, not as a threat.

### 540 B → 544 B: what the hardware-abstraction seam cost

[Issue #42](https://github.com/Zaba505/embedded/issues/42) moved the steady-state I/O onto
[`lib/hal`](../../lib/hal). Doing that also changed the timing mechanism (§3), so the delta is
reported in two parts, each measured on its own commit. One blended number would not say whether
the seam costs anything.

| Build | `.text` | Δ | What changed |
|---|---|---|---|
| Before #42 | **540 B** | — | Periodic SysTick polled for `COUNTFLAG`; blocking waits; direct registers |
| Algorithm only | **544 B** | **+4 B** | Free-running SysTick, non-blocking `step()` machine; **still direct registers** |
| Algorithm + seam (ships) | **544 B** | **+0 B** | The same logic over `lib/hal`; bound by `builtin.os.tag` |

All three are `ReleaseSmall`, built through `dagger call artifacts` and weighed with
`dagger call zig size … text`. `.data` stays 0 and `.bss` stays 16 B in every row: the step
machine's working fields (`due_at`, phase, sample count) live in registers, not RAM.

- **The algorithm cost 4 bytes.** That pays for the drift-free deadline schedule, the
  non-blocking phases, and the clock normalisation a down-counter needs.
- **The seam costs 0 bytes, but not byte-for-byte.** Disassembled side by side, the main loop is
  identical except for register names. Before the loop, one constant 1 is reloaded once from the
  stack where the direct build uses a same-size `mov`, and two instructions are scheduled
  differently.
- **The first version of the seam cost 4 bytes, and the measurement is what found it.** Comparing
  two `hal.Level`s for rungs 1 and 2 (`driven() != level`) made LLVM turn each test into
  `on == (bit ^ 1)`: an `EOR` against a register holding 1, then a `CMP`, where the direct bool
  comparison is one `TEQ`. Two bytes per rung. Comparing `is_high() != on` folds back to `TEQ`;
  the call site in `src/blink.zig` says why. It is the same kind of finding as `Level`'s `u8` tag
  in `lib/hal`: nothing in the source hints at it, and `lib/hal`'s own size gate never compares two
  levels, so only a real consumer could surface it.

Build mode *is* the wall, not code size. The 256 KB region is bank 0 only — Arduino's own script
declares 512 KB, but bank 1 is not exposed as programmable NVM, and a blinky has no use for it. The
one fact that blows the ceiling is the **optimize mode**: a `Debug` build overflows `rom` by ~35 KB
once Zig links in its panic and formatting machinery, which is why `build.zig` defaults to
`ReleaseSmall` and the [README](README.md) warns never to pass a `Debug` `--optimize`. Enforcement is
the linker: a build that overflows `rom` fails to link rather than producing a too-big image.

## 2. Working memory (RAM)

| | Value | Source |
|---|---|---|
| Ceiling | **64 KB** SRAM0 (`0x20000000`–`0x20010000`) | [`link.ld`](link.ld) `ram` region |
| Budget | static **≤ 32 B**; stack the only other consumer | design intent |
| Actual | `.data` **0 B** + `.bss` **16 B** + heap **none** + peak stack **≪ 1 KB** | [README](README.md); [`link.ld`](link.ld) |
| Headroom | **~64 KB** (essentially the whole bank) | ceiling − actual |

**This row went live with the feedback path.** It read `.bss` **0 B** for the whole life of the
project until the firmware acquired something it could be wrong about. The 16 B is one
`LoadState` — four `u32`s: the commanded level, the last sensed level, the clock reading at which
the last settle window opened, and the leaky-bucket mismatch score. That is the entire static
footprint, and it is *deliberately* in memory rather than in registers: the fault response is a
halt, the
[fault response policy](fault-response-policy.md) sends you to an SWD probe to learn why, and state
the optimiser had kept in registers would not survive to be read. It is reached through a `volatile`
pointer for exactly that reason.

Nothing else is static, and there is still **no heap** — freestanding Zig links no allocator and
`single_threaded = true` strips the threading machinery ([`build.zig`](build.zig)). So the entire
64 KB is available to the **stack**, which is the only RAM consumer and the only risk. The Cortex-M3
has no MMU and no guard page, so a runaway stack would corrupt `.data`/`.bss` silently — but the
call graph is a bounded, non-recursive chain
(`resetHandler` → `main` → `Blinker.step` → `command` / `sample`, all inlined into `main` at
`ReleaseSmall`, and still non-recursive), so peak depth is a few dozen bytes against a 64 KB
region. `_estack` is pinned to the top of `ram` in [`link.ld`](link.ld). The **heap: none** line
matters for the future: the moment a project here reaches for an allocator (a `steth-*` audio
buffer, say) this row goes live and needs a real static budget.

## 3. Timing

| | Value | Source |
|---|---|---|
| Core clock | **4 MHz** internal fast RC (`MCK`, reset default — no PLL), accuracy ~few % | [`src/board.zig`](src/board.zig) `mck_hz` |
| Hard deadline(s) | **none** — 1 Hz blink is a soft target; RC-grade accuracy is "fine for a blink, not a time reference" | [`src/board.zig`](src/board.zig) |
| Counter-width ceiling | SysTick is a **24-bit** counter, reload max **16,777,215** (`0xFF_FFFF`) | ARMv7-M SysTick; [`src/sam3x8e.zig`](src/sam3x8e.zig) |
| How it is used | reload = **`0xFF_FFFF`**, the full width: a free-running clock that wraps every 2²⁴ ticks ≈ **4.19 s** | [`src/main.zig`](src/main.zig); [`src/board.zig`](src/board.zig) |
| Measurable interval | **half** the range, 2²³ ticks ≈ **2.10 s** — what a wrapping elapsed-time comparison can tell apart from a wrap | `lib/hal` `Clock.ticks_for_ms` |
| Actual / margin | half period = **2,000,000** ticks (500 ms) — fits, **~4.2× under** the measurable interval | [`src/blink.zig`](src/blink.zig) |
| **Settle window** | **1 ms** (`settle_ticks` = 4,000 @ 250 ns/tick) — floor ~3 µs, ceiling 500 ms | [`src/blink.zig`](src/blink.zig); [schematic](hardware/due-blinky.kicad_sch) |
| Settle margin | **~400× above** the floor, **500× below** the ceiling | derived below |

This is the budget's cleanest win, and it is enforced at **compile time**. It also changed shape in
[issue #42](https://github.com/Zaba505/embedded/issues/42), and the new arrangement is still
correct against the 24-bit ceiling. The reasoning:

**Before #42**, SysTick was a *periodic tick source*: reload = 1,999,999, so it wrapped every
500 ms and the loop polled `COUNTFLAG` for the wrap. The ceiling was the reload register itself, so
the guard was `HALF_PERIOD_TICKS − 1 ≤ 0xFF_FFFF`, with ~8.4× margin.

**After #42**, SysTick is a *clock*: it reloads at its full 24 bits and the logic reads the counter
through `lib/hal`'s `FreeRunningCounter`, which needs exactly this arrangement for a down-counter
(its `counts_down` precondition). The blink is now a deadline, "500 ms elapsed since the last half
period began", and elapsed time is a wrapping subtraction modulo 2²⁴. That makes the ceiling
**half** the counter's range, not all of it: an interval longer than 2²³ ticks cannot be told
apart from a short one that wrapped. So the binding limit is now 8,388,608 ticks rather than
16,777,215. 2,000,000 still fits with ~4.2× margin. The guard got *stricter*, and it still costs
zero flash and zero cycles:

- `Clock.ticks_for_ms(500)` in `src/blink.zig` is evaluated at `comptime`, and `lib/hal` fails the
  build with a message naming the counter width if the interval passes half the range.
- `src/board.zig` asserts at `comptime` that the reload `main()` programs equals the width the
  clock backend is told about, since the backend is only a clock if they agree:

```zig
comptime {
    if (chip.SYST_RVR_MAX != hal.Clock(Clock).ticks_max) {
        @compileError("SysTick must reload at the full counter width the blink logic assumes");
    }
}
```

The 4 MHz RC default is still *because of the counter*: at 84 MHz, 500 ms is 42,000,000 ticks,
past both the old ceiling and the new one, and would need a slower SysTick source or a software
divider. And the cadence is still drift-free: the half period is scheduled from the previous one's
start, advanced by exactly 2,000,000 ticks each time, never from whenever the loop got around to
it.

Why not keep the periodic tick? Two other options were weighed and rejected. A fifth `lib/hal`
contract for a periodic tick source would have been more seam for one consumer. Leaving timing
outside the seam entirely would have left the settle window unreachable from a host test, which is
the proposition the tests exist to check. A full-width reload uses the `clock` contract as written,
and the algorithm cost 4 bytes (§1).

### The settle window — a second timing obligation, now real

Sampling the sense input has to wait for `Q1` to settle after `PD1` changes. This started life as a
footnote here ("comfortably ignorable, earns no row of its own") because no firmware sampled
anything. It now has a value, two derived bounds and a `comptime` guard, so it gets the row above
and the derivation below.

**Floor — from the sense topology the schematic chose.** `Q1`'s collector is pulled up by `R3`
(10 kΩ) in parallel with `PA15`'s internal pull-up (50–150 kΩ), so the node rises through
8.3–9.4 kΩ. Against a breadboard node of a few tens of pF — take **50 pF** as the pessimistic
figure — that is `τ ≈ 470 ns`, and `5τ ≈ 2.4 µs` to full settle. The 2N3904's own switching times
(`t_on` ~35 ns, `t_off` ~250 ns) are the same order and smaller. **Call the floor 3 µs.** The
*falling* edge is faster still, because `Q1` pulls the node down actively rather than through a
resistor — so the rising edge is what sets the bound.

**Ceiling — from the blink.** The window plus the two inter-sample gaps must fit inside the 500 ms
half period, or the verification would consume the thing it verifies.

**Chosen: 1 ms.** ~400× the floor and 1/500th of the ceiling. Margin that large in both directions
means neither breadboard stray capacitance nor the RC oscillator's few-percent drift can close it,
and it costs 0.2 % of a half period — invisible to the eye. Both bounds are guarded at compile time:

```zig
comptime {
    if (settle_ticks < settle_floor_ticks) {
        @compileError("settle window is below the sense node's RC response floor; see resource-budget.md §3");
    }
    if (settle_ticks + (sample_count - 1) * sample_gap_ticks >= half_period_ticks) {
        @compileError("settle window plus sample gaps does not fit inside the 500 ms half period");
    }
}
```

**The obligation is that the wait is bounded by the counter and by nothing else.** Since #42 there
is no spin at all inside the logic: each sample is a deadline on SysTick, checked on the next
`step()`, and no sense reading can move it. "Spin until the sense agrees" would hang on precisely
the failure being detected — a dead `D1` — which is the trap
[style guide §4.2](../../docs/zig-style-guide.md) exists to name. Bounded wait, then a verdict,
always. The settle window opens at the clock reading taken after rungs 1 and 2, so it is a full
1 ms however late the poll was. The 1 µs sample gaps are lower bounds, and in practice the poll
loop's own latency is longer than they are. That was already true of the spin waits it replaced.
The blink cadence is untouched: the half period is scheduled from its own start, not from when
verification finished, so the ~1 ms of verification does not accumulate.

**Now host-tested.** Because the waits are deadlines rather than spins, a host test drives them
with `lib/hal`'s fake counter: 5 s of modelled blinking, the settle window, and the 24-bit wrap
each cost microseconds of real time (`src/blink.zig`, bottom). The test cannot check the timing
*margins*, since host wall-clock says nothing about the target. It does check that the logic keeps
to its own deadlines.

## 4. Electrical / I/O limits

Three pins now, not one: the LED on `PD1`, the current-sense input on `PA15`, and the fault lamp on
`PB26`. Every figure below is derived on the [schematic](hardware/due-blinky.kicad_sch) and cited
there against the SAM3X datasheet (Atmel-11057C).

**The two LED pins are the reverse of this table's first version.** The board was built with `D1` on
`D26` and `D2` on `D22`, and the schematic now matches the bench. Every row below is restated against
the as-built assignment — which matters here more than anywhere else in the project, because `PB26`
and `PD1` sit in *different* datasheet current groups, so the swap moved a ceiling rather than just
a label.

| | Value | Source |
|---|---|---|
| I/O voltage tolerance | **3.3 V** — **not 5 V-tolerant**; 5 V damages the board | SAM3X datasheet; [README](README.md) |
| Per-pin source ceiling, `PD1` (`D1`) / `PA15` | **`IOH = −15 mA`** — both are **Group 1** (`PA[14–15]`, `PD[0–30]`) | table 45-2, note 2 |
| Per-pin source ceiling, `PB26` (`D2`) | **`IOH = −3 mA`** at `VOH = VDDIO − 0.4 V` — **Group 2** (`PB[25–31]`), *not* the −15 mA Group 1 | table 45-2, note 3 |
| Logic thresholds at the sense input | `VIL` max **0.99 V**, `VIH` min **2.31 V** (`0.3`/`0.7 × VDDIO`); `Vhys` 150–500 mV | table 45-2 |
| Budget | `D1` **≤ 2 mA** via 560 Ω; `D2` **≤ 2 mA** via 1 kΩ; sense network off the `+3V3` rail | schematic |
| Actual — `PD1` (`D1`) | **1.16 mA** nominal, **1.88 mA** worst case → **13 %** of ceiling, 13.1 mA headroom | schematic |
| Actual — `PB26` (`D2`) | **1.10 mA** nominal, **1.40 mA** worst case → **47 %** of ceiling, 1.60 mA headroom | schematic |
| Actual — `PA15` (sense) | an input; ≤ **18 nA** leakage, ≤ **66 µA** sourced by its internal pull-up | table 45-2, §31.5.1 |
| Off-pin draw | `R3` pulls **0.31 mA** from the `+3V3` **rail** while `D1` is lit — not a pin budget | schematic |
| Total device current | **3.66 mA** with both LEDs lit — still trivial | schematic |

The per-pin ceiling is the subtle one, and the swap is what makes it worth restating. `PB26`'s
datasheet **group** caps it at −3 mA, a fifth of the −15 mA that the Group-1 pins allow (and well
under the flat 8 mA Arduino's own datasheet quotes), so whatever hangs off `PB26` must be sized
against −3 mA and not the number most Due pinouts give. As built that is `D2`, the fault lamp, at
47 % of its ceiling. The load — the branch that actually carries current, and the one that used to
be against that wall at 63 % — now sits on `PD1`'s −15 mA at 13 %.

**That was survivable only because `R4` was sized to the −3 mA rule regardless of the pin it landed
on.** The schematic said so explicitly when `D2` was still drawn on a Group-1 pin: "no jumper on this
sheet can put a pin out of spec wherever it ends up." The jumper then ended up somewhere else, and it
did not. The same guarantee now runs the other way: keep `R4` **≥ 470 Ω** — (3.30 − 1.90)/0.003 is
where `D2` would reach `PB26`'s −3 mA.

**`R1` is 560 Ω, and after the swap that is a choice rather than a limit.** `Q1`'s base-emitter
junction takes ~0.7 V out of the same 3.3 V that `D1` and its limit resistor share, so the original
1 kΩ would have left `D1` at ~0.65 mA; 560 Ω restores 1.16 mA nominal, about 17 % dimmer than the
pre-feedback circuit. What has changed is *why* 560 Ω: on `PB26` it was the value that held the worst
case under two thirds of a −3 mA ceiling, and **330 Ω (3.18 mA) and 220 Ω (4.77 mA) were both
illegal there.** On `PD1` none of them comes near −15 mA — even 220 Ω is 32 % of it — so the per-pin
ceiling no longer constrains `R1` at all. It is retained at 560 Ω because it is what is built, it is
adequate, and every saturation and sense figure on the sheet is derived at it. 470 Ω remains legal
and is now merely brighter rather than the practical floor.

Voltage is a hard fact rather than a budget, and there are now **two** places to get it wrong: the
header pin next to `D22` is +5 V, and on the 24-pin power header `+3V3` sits directly beside `+5V`.
A one-position slip at either feeds 5 V into a 3.3 V pin, which the README flags in bold.

The **logic thresholds are new to this table** because the design now has an input to satisfy, and
they are the constraint that shaped the circuit: `VIL`…`VIH` leaves a forbidden band of
0.99–2.31 V, and a passive tap on the LED could only ever reach `VOH − Vf ≤ 1.70 V` — inside it. The
drawn topology clears the band by 0.79 V low and 0.99 V high.

## 5. Project-specific resources

**One, new with the feedback path: diagnostic channels.** The other three candidates remain
deliberate absences.

### 5.1 Diagnostic channels

| | Value | Source |
|---|---|---|
| Ceiling | **2** channels readable without instrumentation — `D1` and `D2` — plus SWD, which needs a probe | [schematic](hardware/due-blinky.kicad_sch) |
| Budget | at least **one** channel that survives a *load* fault, i.e. shares no component with `D1`'s branch | second-indicator decision, on the schematic |
| Actual | `D1` (1 Hz blink, or its absence) and `D2` (solid, fault only — **now driven**, by the detected-fault path) — `D2`'s path is disjoint from `D1`/`R1`/`R2`/`R3`/`Q1` | schematic; [`src/blink.zig`](src/blink.zig) |
| Headroom | **none spare** — a third channel would cost another pin, another jumper and another part | — |

This row exists because the feedback path created a failure mode the old design could not have had:
the board can now *detect* that its load did not light, and `D1` was the only way it had to say so —
the report would have travelled through the failed part. Bounding the channels, and requiring that
one of them share nothing with the load, is the same "bound every resource at design time" discipline
the four rows above apply, pointed at observability instead of at flash or current. The regress stops
at two because `D2` may only ever assert **fault**: every way it can fail lands on dark, which is
also the no-fault state, so a broken watcher costs an alarm and can never manufacture one.

### 5.2 Still none

- **Energy / battery:** none. The board is USB-powered; there is no sleep state, duty-cycle, or
  battery life to budget (a `WFI`-based low-power design *would* add an energy row). The sense
  network's 0.31 mA of rail draw is an electrical figure (§4), not an energy budget.
- **I/O bandwidth:** none. The firmware masters no bus — no I²C/SPI/UART, no sensor sample rate. Its
  entire I/O surface is a handful of register writes plus, per transition, two register readbacks
  and three level polls of the sense input — bounded by construction, and nowhere near a rate worth
  budgeting.
- **Interrupt latency:** none. The design is **poll-driven, not interrupt-driven** — SysTick's
  counter is read in the main loop with its interrupt left disabled, and the one wired interrupt
  vector (SysTick) points at the fault trap precisely so a spurious interrupt *stops* the board
  rather than being serviced. There is no ISR
  whose latency needs budgeting, and the sense input is a level to sample rather than an edge to catch.

That this list is *almost* empty is the same measurement the [research study](../../docs/research/tigerbeetle-for-embedded.md)
makes from the other direction: the blinky has almost no I/O surface, which is why heavier machinery
(a fault-injection harness, a simulator) is still not worth building here. What the feedback path
adds is the cheapest possible instance of that machinery in hardware instead — pulling `D1` out of
the breadboard is fault injection with no code at all, and the firmware now notices, drives `D2`,
and halts. That is the manual ancestor of the software harness in
[issue #19](https://github.com/Zaba505/embedded/issues/19).
