# Bill of materials — `smart-light`

Everything needed to build the five sheets of [`smart-light.kicad_sch`](smart-light.kicad_sch)
(sheets 2–6), reconciled against what is already on the bench.

**The schematic is the source of truth.** Reference designators, values and the reasoning behind
them live on the sheets. This file says which part to buy, where to buy it, what you already have,
and what to check when parts arrive. Where it repeats a rule from a sheet, the sheet wins.

**This file sanctions no substitutions.** Every part below is the part the sheets were derived
against. Changing one is a schematic change, not a procurement decision. This file's own history
shows why: sourcing found the first revision's MOSFET obsolete, and the fix was a schematic change to
Q1 (see [Q1](#q1--read-before-you-buy)), not a quiet swap at checkout.

Links go to distributors that list the exact part number. Prices are what those pages showed on
2026-12-05. **Treat them as indicative, not as a quote**, and treat stock levels the same way.

**On hand by assumption:** the Arduino Due, a Raspberry Pi, and everything
[blinky's BOM](../../arduino-due/blinky/hardware/BOM.md) bought. Blinky's resistors were bought in
bulk from DigiKey, and the blinky breadboard build is **taken apart** for this project, so its
breadboard, jumpers and loose parts are free to reuse.

## To buy — the circuit itself

| Ref | Value | Qty | Buy | Notes |
| --- | --- | --- | --- | --- |
| Q1 | IRLB3813PbF, N-channel MOSFET, TO-220AB | 1 (2 suggested) | [DigiKey IRLB3813PBF](https://www.digikey.com/en/products/detail/infineon-technologies/IRLB3813PBF/2118485) (Infineon), ~$2.81 | **Read [the Q1 section](#q1--read-before-you-buy) before ordering.** A spare costs less than a stalled bench if a gate gets zapped. |
| R2 | 12 kΩ, 1/4 W, ±5% | 1 | [DigiKey CF14JT12K0](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT12K0/1741282) (Stackpole), ~$0.10 | Gate pulldown. **Do not omit or resize. 100 kΩ is forbidden.** See [R2](#r2--12-kω-and-nothing-else). |
| R3, R5 | 4.7 kΩ, 1/4 W, ±5% | 2 | [DigiKey CF14JT4K70](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT4K70/1741428), ~$0.10 | Wall-switch and Pi-button pull-ups. R5 must beat the Pi's 50 kΩ default pull-down (sheet 5). A 47 kΩ looks the same on paper and fails warm. |
| R4, R6 | 470 Ω, 1/4 W, ±5% | 2 | [DigiKey CF14JT470R](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT470R/1741440), ~$0.10 | Contact-current limit, 7.0 mA. **Yellow-violet-brown, one band from R3/R5's yellow-violet-red.** |
| R8–R11 | 220 Ω, 1/4 W, ±5% | 4 | [DigiKey CF14JT220R](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT220R/1741346), ~$0.10 | UART series, **one per pin, four not two** (sheet 6). Red-red-brown, not 2.2 kΩ's red-red-red. |
| R14 | 330 Ω, 1/4 W, ±5% | 1 | [DigiKey CF14JT330R](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT330R/1741399), ~$0.10 | D2's series resistor. Dissipates 27 mW, the most of any resistor here, and well inside 1/4 W. |
| C1 | 220 µF, 16 V, aluminium electrolytic, radial | 1 | [Adafruit 2192 — 220 µF 16 V, 10-pack, $2.95](https://www.adafruit.com/product/2192) · or [DigiKey EEU-FR1C221](https://www.digikey.com/en/products/detail/panasonic-electronic-components/EEU-FR1C221/2433527) (Panasonic, 2.5 mm leads) | Load-rail bulk. **Polarized. Rated 16 V or higher; never less.** A 6.3 mm can with 2.5 mm leads drops straight into a breadboard. Avoid the `EEU-FR1C221B` suffix: same rating, 5 mm leads. |
| C2–C4 | 100 nF, 50 V, X7R ceramic, radial | 3 | [DigiKey C320C104K5R5TA](https://www.digikey.com/en/products/detail/kemet/C320C104K5R5TA/818040) (KEMET), ~$1.49 | C2 decouples the load rail; C3/C4 are the debounce caps. **0.1″ (2.54 mm) lead spacing**: breadboard pitch, no bending. Not polarized. |
| SW1 | SPST **maintained** toggle, on-off | 1 | [DigiKey A11JP](https://www.digikey.com/en/products/detail/nkk-switches/A11JP/1052844) (NKK), ~$7 | The wall switch. **Must stay where you leave it.** See [SW1 and SW2](#sw1-and-sw2--one-of-each-not-two-of-either). It sits at the far end of a two-wire harness (sheet 4), so solder a lead to each pin. |
| SW2 | SPST **momentary** tactile button, 6 mm | 1 | [Adafruit 367 — 6 mm tactile, 20-pack, $2.50](https://www.adafruit.com/product/367) | The Pi button. Only its closing edge is an event. Four legs, internally two pairs: see the on-arrival check. |
| PS3 | 5 V, ≥ 2 A, **regulated** switching supply, 2.1 mm centre-positive | 1 | [Adafruit 276 — 5 V 2 A switching supply, UL listed, $7.95](https://www.adafruit.com/product/276) | The dedicated load supply, a **third** supply separate from PS1 and PS2. Adafruit: *"a clean regulated 5V output at up to 2000mA"*. See [PS3](#ps3--regulated-separate-and-where-the-star-is). |
| — | 2.1 mm DC barrel jack, breadboard-friendly | 1 | [Adafruit 373 — breadboard-friendly 2.1 mm DC jack, $0.95](https://www.adafruit.com/product/373) | Lands PS3 on the breadboard, and its negative pin is where the **star ground** is made. **Never use the side pin**; see [PS3](#ps3--regulated-separate-and-where-the-star-is). |

All resistors are Stackpole CF series carbon film, the same family blinky's came from, so they match
the stock already in the drawer. If you buy in bulk as you did for blinky, 12 kΩ, 4.7 kΩ, 470 Ω,
220 Ω and 330 Ω are all values a later project will want.

## To buy — to build it on the bench

| Item | Qty | Buy | Notes |
| --- | --- | --- | --- |
| Solderless breadboard, half-size | 1 more (2 in total) | [Adafruit 64 — 400 tie points, $4.95](https://www.adafruit.com/product/64) | Blinky's half-size board is the other one. See [breadboards](#breadboards--two-half-size-one-per-controller). |
| Female–male jumper wires, 0.1″, 150 mm | 6 min. | [Adafruit 1954 — 20 × 6″ (150 mm), $1.95](https://www.adafruit.com/product/1954) | **New for this project.** The Pi's J8 is a *male* header, and blinky only ever plugged into the Due's female headers. See [jumpers](#jumpers--and-the-5-v-pin-beside-each-header). |

## Not purchased — and why

| Ref | What | Why not bought |
| --- | --- | --- |
| A1 | Arduino Due | On hand. |
| A2 | Raspberry Pi — **the board on hand is a Pi 3 Model B, v1.2** | On hand. **It is not the 3 Model B+ the schematic pins.** See [the Pi on hand](#a2--the-pi-on-hand-is-a-3-model-b-not-a-3-model-b). |
| PS1 | The Pi's 5 V, ≥ 2.5 A micro-USB supply | Comes with the Pi's existing setup. Nothing in this design adds to it (sheet 2). Do **not** feed the Pi from the Due's +5V pin or from PS3. |
| PS2 | The Due's supply: the USB Micro-B cable on the Programming port | Blinky's BOM bought the cable. 7–12 V on `VIN` also works and, per sheet 2's caveat, avoids tying the two boards' grounds through a shared host PC. |
| J1, J2 | Due `D22`–`D53` header, LHS row | Fitted to the Due. |
| J3 | Due 24-pin header (`+3V3`, `GND`) | Fitted to the Due. |
| J4 | Due 26-pin header (`TX1`, `RX1`) | Fitted to the Due. |
| J5, J6 | Pi 40-pin J8 header | Fitted to the Pi. The sheets draw it twice, as J5 (sheet 6) and J6 (sheet 5). It is one physical header. |
| R1, R7 | 1 kΩ, ×2 | Blinky stock: see the [reconciliation](#reconciliation-against-blinkys-stock). |
| R12, R13 | 10 kΩ, ×2 | Blinky stock. |
| D1, D2 | 5 mm red LED, diffused, ×2 | Blinky stock. The sheets specify *"the same 5 mm part as D1 and as blinky's"*. |

### Reconciliation against blinky's stock

Blinky's BOM bought the parts below. Taking the blinky build apart returns everything it used, so
what is free is *everything blinky bought*, not just the spares.

| Part | Blinky bought | Blinky used (returned on teardown) | Smart light needs | Covered? |
| --- | --- | --- | --- | --- |
| 1 kΩ, [CF14JT1K00](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT1K00/1741314) | bulk, DigiKey | 1 (R4) | **2** — R1, R7 | Yes, **if at least 2 are in the drawer**. Count before ordering; if short, add CF14JT1K00 to the DigiKey order. |
| 10 kΩ, [CF14JT10K0](https://www.digikey.com/en/products/detail/stackpole-electronics-inc/CF14JT10K0/1741265) | bulk, DigiKey | 2 (R2, R3) | **2** — R12, R13 | Yes, same condition: count at least 2. |
| 560 Ω, CF14JT560R | bulk, DigiKey | 1 (R1) | 0 | Not used here. |
| Red LED, [Adafruit 299](https://www.adafruit.com/product/299), 25-pack | 1 pack | 1 (D1) | **2** — D1, D2 | Yes, 25 in the pack. |
| Green LED, Adafruit 298, 25-pack | 1 pack | 1 (D2) | 0 | Not used. **Do not fit a green as D2**: the sheet derives D2's current from a red LED's 1.8–2.1 V Vf. |
| 2N3904, onsemi | 1 | 1 (Q1) | 0 | Not used. **It is not a substitute for Q1**, not even at 9 mA. |
| Half-size breadboard, Adafruit 64 | 1 | 1 | 2 | One covered. Buy one more (above). |
| Male–male jumpers, [Adafruit 758](https://www.adafruit.com/product/758), 40 × 150 mm | 40 | 5 | ~11 off-board, plus on-board links | Yes. |
| USB Micro-B cable | 1 | 1 | 1 (PS2) | Yes. |
| Multimeter with continuity | — | — | 1 | Yes: the [on-arrival checks](#check-on-arrival-before-fitting-anything) depend on it. |

**Do not take R2 from the 10 kΩ stock.** It is 10 kΩ in the drawer and 12 kΩ on the sheet. See
[R2](#r2--12-kω-and-nothing-else).

## Q1 — read before you buy

**Buy the IRLB3813PbF.** The sheet was first drawn against the IRLB8721PbF, which DigiKey, Mouser US
and Newark list as obsolete or no longer sold, and Adafruit (355) as out of stock. Sheet 3 now draws
the IRLB3813PbF, the part DigiKey lists as the manufacturer's recommended replacement, and every
number on sheet 3 and sheet 2 was re-derived against its datasheet. If you already hold an
IRLB8721PbF, it is *not* what the sheets now say: `Ciss` differs by 8× and sheet 2's ground-bounce
figure moves with it.

**"Logic-level MOSFET" is not a substitute.** Sheet 3's default-OFF argument is a rule about one
parameter, and any part that ever replaces Q1 must satisfy both halves of it:

1. **Off at reset.** Its *minimum* `V_GS(th)` must stay above the **0.63 V** the gate sits at out of
   reset (the SAM3X's internal pull-up at its 50 kΩ minimum, against R1 + R2), **with the sheet's
   margin**. The IRLB3813PbF's 1.35 V minimum gives 2.1×. A part chosen for "low threshold" can have
   a minimum below 0.63 V and sit half-enhanced on an unprogrammed board.
2. **On at 3.05 V.** It must be fully enhanced at the **3.05 V** the R1/R2 divider delivers: a
   maximum `V_GS(th)` comfortably below 3.05 V (the IRLB3813PbF's is 2.35 V), and `R_DS(on)`
   characterized at `V_GS` = 4.5 V or lower. A "big and cheap" standard-threshold TO-220 (IRF540
   class, `V_GS(th)` up to 4 V) never enhances at 3.05 V.

Both failures look like a firmware bug, and neither one is. **And meeting both rules still does not
make a part sanctioned.** A different part means a schematic change: re-derive sheet 3, re-export,
and re-run ERC. That is exactly what happened when the 8721 went obsolete.

## R2 — 12 kΩ and nothing else

**Do not omit or resize R2.** 12 kΩ is in the E12 series, but it is missing from many hobby
assortments, and it is the value a buyer is most likely to improvise.

**100 kΩ is the forbidden value.** It is the textbook gate pulldown, and it is the exact value
sheet 3 exists to rule out. Against the SAM3X's reset-enabled pull-up, 100 kΩ holds the gate at
**2.18 V** at reset. That is above Q1's 1.90 V *typical* threshold, so the light glows with no
firmware running, and no firmware can fix that because none is running.

Blinky's leftover 10 kΩ is not a stand-in either. It happens to land on the safe side, but it is not
the value the sheet was derived at, and this file sanctions nothing the schematic doesn't.

## SW1 and SW2 — one of each, not two of either

**SW1 must be a maintained switch**, the kind that stays where you left it, because that is what a
wall switch is. The state machine treats an edge in *either* direction on SW1 as one toggle. **A
momentary button in SW1's place produces two edges per press — toggle, toggle — so every press
returns the light to where it started.** It reads exactly like broken firmware.

The SW2 pack (Adafruit 367) holds twenty tactile buttons, and fitting one of them as SW1 is the
natural impulse. Don't. SW2 is momentary, and only its closing edge is an event.

## PS3 — regulated, separate, and where the star is

**Regulated.** A "5 V" label is not "regulated". An unregulated wall adapter (a transformer brick)
reads well above its nameplate at light load, and D2's 9 mA is about as light a load as exists.
**Unregulated adapters are excluded.** The Adafruit 276 is a regulated switching supply.

**Separate.** The design keeps **three 5 V rails that are never bridged** (sheet 2). PS3 is a third
supply. The Pi's supply (PS1) and the Due's USB (PS2) do not count, the Due's +5V header pin is
deliberately unused, and anything that feeds two of the three rails at once (a shared USB hub, for
example) breaks the rule.

**Landing it, and the star ground.** PS3's barrel plug goes into the Adafruit 373 jack on the
breadboard. Adafruit documents the 373's pins as follows: **the pin at the end of the jack is
positive, the middle pin is negative, and the side pin is switched**. The side pin is tied to
negative when no plug is in and **floats when a plug is inserted**.

- The **middle (negative) pin's breadboard strip is PS3's negative terminal**, the one node where
  sheet 2 puts the star ground. Its three legs land in that strip: leg 1 to Q1's source, leg 2 to the
  Due's GND at LHS position 18, and leg 3 to the Pi's GND at J8 pin 14. That is four holes of a
  five-hole strip. Nothing else lands there, and it is **not** a rail.
- **Never use the side pin for ground.** It reads as ground with the plug out and disconnects the
  moment PS3 is plugged in, which removes star leg 2 and leaves Q1's `V_GS` undefined.

## A2 — the Pi on hand is a 3 Model B, not a 3 Model B+

The schematic (`A2`) and the README pin the reference build as a **Raspberry Pi 3 Model B+**
(BCM2837B0, 1.4 GHz). **The board on hand is a Raspberry Pi 3 Model B, v1.2** (BCM2837, 1.2 GHz).

Nothing on the sheets changes. J8 is the same 40-pin header with the same pinout, and sheet 5 is
explicit that the model constrains firmware-side facts only: target triple, kernel image name, load
address and peripheral base. Its PS1 requirement is the same 5 V, 2.5 A micro-USB supply. **This is
flagged to [#36](https://github.com/Zaba505/embedded/issues/36)** (Pi bare-metal boot), which pins
the model for firmware and decides whether the reference build moves to the board actually on hand.
`A2`'s value on the sheet is left as drawn until #36 decides.

## Breadboards — two half-size, one per controller

The netlist has **20 distinct breadboard nodes**, which would fit numerically on one half-size board's
60 five-hole strips. Rails are what don't fit. A half-size board has four rail strips, and there
are four supply-type nets (`+3V3_DUE`, `+3V3_PI`, `+5V_LOAD` and ground). Two rules on the sheets
forbid sharing them:

- **`+3V3_DUE` and `+3V3_PI` are separate regulators and are never tied** (sheet 2). On one board,
  one wrong jumper between adjacent rails ties them.
- **The load return gets its own wire and never runs along a rail that anything else calls ground**
  (sheet 2).

Two half-size boards, one for each controller's subcircuits, make bridging the two 3.3 V rails
physically impossible rather than merely wrong. They cost $4.95, since blinky's board is the other
one. A single full-size board (Adafruit 239) doesn't help: it still has only four rail strips. Where
each part goes on which board is the build stories' call, not this file's.

## Jumpers — and the 5 V pin beside each header

Off-board connections, by header. The sheets are the authority. This list only sizes the purchase.

**Arduino Due: male–male** (its headers are female), **7 leads**, from blinky's Adafruit 758 stock:

| Signal | Header, position |
| --- | --- |
| `D24` (Q1 gate, through R1) | `D22`–`D53` LHS, pos 3 |
| `D26` (wall switch) | `D22`–`D53` LHS, pos 4 |
| `TX1` / `D18` | 26-pin, pos 23 |
| `RX1` / `D19` | 26-pin, pos 24 |
| `+3V3` | 24-pin, pos 4 |
| `GND`, wall-switch return | 24-pin, pos 6 |
| `GND`, **star leg 2** | `D22`–`D53` LHS, pos 18 |

> **`+5V` is position 1 on both rows of the `D22`–`D53` header, and `D24` is the third pin in.** A
> two-position slip lands 5 V on a node tied to `PA15` through 1 kΩ, which back-feeds 5 V into the
> pin and exceeds the SAM3X's +4.0 V absolute maximum (table 45-1). Count twice. Confirm position 18
> is ground with a continuity check against a known GND pin, **with PS3 unplugged**, before applying
> power.

**Raspberry Pi: female–male** (J8 is a male header), **6 leads**, from the new Adafruit 1954 pack:

| Signal | J8 pin |
| --- | --- |
| `GPIO17` (D1, through R7) | 11 |
| `GPIO27` (SW2) | 13 |
| `GPIO14` / `TXD0` | 8 |
| `GPIO15` / `RXD0` | 10 |
| `3V3` | 1 or 17 |
| `GND`, **star leg 3** | 14 |

> **Pins 2 and 4 are 5 V, and pin 2 sits directly opposite pin 1's 3V3.** Pin 1 is the square pad,
> at the end nearest the micro-SD card. `GPIO14` on pin 8 is two positions from pin 4. A slip on the
> even row puts 5 V on a 3.3 V pin, which triggers latch-up that shorts the 3V3 rail inside the die,
> and the board does not recover. Confirm pin 1 against the silkscreen and ring out your ground
> before applying power.

**Between boards and to PS3, male–male**, also from blinky's stock: the two-wire UART harness, star
legs 1 and 3, and SW1's two-wire harness (solder a jumper half to each SW1 pin, or use clip leads).
**The UART harness is two wires, TX and RX, with no ground wire** (sheet 6). Ground is shared at the
star, and a third wire closes a loop around the load return. Keep it under about 300 mm, which the
150 mm jumpers satisfy.

## Tools

A **multimeter with continuity and diode-test modes** (blinky's), and a **soldering iron** for SW1's
two leads. Both header warnings above, and most of the checks below, depend on the meter.

## Check on arrival, before fitting anything

A datasheet tells you what a part *should* be. These checks are about what was actually shipped, and
what the bag it came in actually holds.

1. **Meter every resistor before it goes in the board.** Four-band 5% parts differ by one band
   within the same network:
   - **4.7 kΩ vs 470 Ω** (R3/R5 vs R4/R6): yellow-violet-**red** vs yellow-violet-**brown**. A
     swapped pair still "works" on the bench, just not as the sheet derived it.
   - **12 kΩ vs 10 kΩ** (R2 vs blinky's leftovers): brown-**red**-orange vs brown-**black**-orange.
   - **220 Ω vs 2.2 kΩ** (R8–R11): red-red-**brown** vs red-red-**red**.
   - And confirm R2 does not read anywhere near **100 kΩ** (brown-black-yellow).
2. **Q1: confirm the marking and the pinout against the package you were shipped**, not against the
   sheet or a pinout picture.
   - The marking reads **3813**. Not 8721, and not anything else.
   - Facing the printed side with the leads down, the pins are **G-D-S, left to right**.
   - **The metal tab is the drain**, electrically. Meter continuity from the tab to the *middle* lead
     to confirm it. It also means the tab is live at D2's cathode node, so keep it clear of other
     leads and jumpers.
   - Diode test: briefly touch G to S first to discharge the gate. Then **red probe on S, black on
     D** should show the body diode (roughly 0.4–0.7 V), and the reverse should read open.
3. **PS3: measure the no-load output and its polarity at the breadboard jack, before connecting
   anything else to it.** With only the 373 jack fitted and PS3 plugged in, put the red probe on
   the end pin and the black on the middle pin. It should read **positive and close to 5.0 V**.
   Negative means reversed. Well above 5 V at no load means the supply is not regulated: stop and
   replace it. Then confirm the side pin **floats** with the plug in (no continuity to the middle
   pin), so you know which pin the star must not use.
4. **C1: confirm the polarity marking.** The stripe of minus signs on the can, and the shorter lead,
   is **negative**: it goes to ground, and the other lead goes to `+5V_LOAD`. Confirm the can reads
   **16 V or higher**.
5. **SW1: confirm it holds continuity in its closed position, hands off.** Flip it closed, let go,
   and meter continuity across the two pins. Then flip it open: it must read open. Do both directions
   a few times. A switch that only conducts while held is a momentary, and it is the wrong part.
6. **SW2: find which legs are which.** The four legs are two internally joined pairs. Meter it: the
   two legs you use must read **open at rest and closed only while pressed**. Fitted a quarter-turn
   wrong, the button reads permanently pressed, and `GPIO27` sits low as if someone were holding it.
