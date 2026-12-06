//! The board: what the committed schematic decided, as data -- and which
//! hardware the blink logic is bound to on target and on the host.
//!
//! hardware/due-blinky.kicad_sch is the source of truth for every fact here --
//! which pin drives which LED, which way the sense input is polarized, what the
//! clock runs at. Nothing in this file is chosen by the firmware; it is copied
//! from the diagram so the rest of the code can name a pin by what it IS rather
//! than by an open-coded `1 << 26`.
//!
//! The second half binds those facts to `lib/hal` backends. On the board each
//! line is a memory-mapped backend at its real register; on the host it is
//! one of `hal.fake`'s stand-ins. The choice is made once, here, by
//! `builtin.os.tag` -- never by a conditional around the logic, which is
//! written once in `blink.zig` and never learns which it got.

const builtin = @import("builtin");
const hal = @import("hal");
const chip = @import("sam3x8e.zig");

/// PD1 == digital pin 26 == `D1`, the blink indicator. Active high.
/// Confirmed against ArduinoCore-sam/variants/arduino_due_x/variant.cpp
/// (entry `// PIN 26`: `{ PIOD, PIO_PD1, ID_PIOD, ... }`).
pub const led_mask: u32 = 1 << 1;

/// PA15 == digital pin 24 == the current-sense input, `Q1`'s collector.
/// ACTIVE LOW: it reads 0 while `D1` conducts and 1 while it does not. That
/// polarity is fixed by the schematic's topology box, not chosen here.
pub const sense_mask: u32 = 1 << 15;
pub const sense_active_low = true;

/// PB26 == digital pin 22 == `D2`, the fault lamp. Active high, and it may only
/// ever assert FAULT. It never blinks: solid on, or dark. That is what stops
/// the "who watches the watcher" regress -- every way `D2` can fail lands on
/// dark, which is also the no-fault state, so the alarm can be lost but never
/// counterfeited.
pub const lamp_mask: u32 = 1 << 26;

/// No PLL is brought up, so the master clock is still the 4 MHz internal fast
/// RC oscillator the chip selects out of reset. (Arduino's SystemInit() climbs
/// to 84 MHz; this deliberately does not.) Accuracy is that of the RC
/// oscillator, a few percent -- fine for a blink, not a time reference.
/// SysTick is clocked from it directly (`SYST_CSR.CLKSOURCE` = processor).
pub const mck_hz: u32 = 4_000_000;

/// SysTick's counter width. It is programmed to reload at this full width, so
/// that it is a free-running clock rather than a periodic tick: see
/// resource-budget.md §3 for why the blink is timed this way.
pub const systick_bits: u6 = 24;

// --- The backends -----------------------------------------------------------

/// Whether this build is for the board. Anything else is a host build of the
/// logic, bound to the fakes.
pub const on_target = builtin.os.tag == .freestanding;

/// `D1`, the load. Set/clear pair plus `PIO_ODSR` -- the readback rung 1 uses.
pub const Led = if (on_target) hal.mmio.SetClearOutput(.{
    .set = chip.PIOD_SODR,
    .clear = chip.PIOD_CODR,
    .state = chip.PIOD_ODSR,
    .mask = led_mask,
}) else hal.fake.Output;

/// `D1`'s pad, read from the input side: `PIO_PDSR` on the same pin -- rung 2.
/// The `digital_out` contract has no place for a pin-level readback (its
/// `driven()` is the output register, rung 1), so the pad crosses the seam as
/// what it electrically is: an input on the same pin.
pub const LedPad = if (on_target) hal.mmio.LevelInput(.{
    .level = chip.PIOD_PDSR,
    .mask = led_mask,
}) else PadWire;

/// The current sense, `Q1`'s collector -- rung 3. Active low, so the backend
/// reports `.high` while `D1` conducts and the logic never inverts anything.
pub const Sense = if (on_target) hal.mmio.LevelInput(.{
    .level = chip.PIOA_PDSR,
    .mask = sense_mask,
    .active_low = sense_active_low,
}) else hal.fake.Input;

/// `D2`, the fault lamp. Behind the seam too: the fault response's order --
/// safe state, THEN report -- is logic, and putting the lamp here is what lets
/// a host test check that a detected fault really lights it. `PIOB_ODSR` is
/// the one register this adds; the firmware never calls `driven()` on the lamp,
/// so on target it is never actually read.
pub const Lamp = if (on_target) hal.mmio.SetClearOutput(.{
    .set = chip.PIOB_SODR,
    .clear = chip.PIOB_CODR,
    .state = chip.PIOB_ODSR,
    .mask = lamp_mask,
}) else hal.fake.Output;

/// SysTick, reloaded at its full width and read as an up-counting clock. On the
/// host, a fake counter of the same rate and width, so every tick constant the
/// logic derives -- and every wrap -- is the same number in both builds.
pub const Clock = if (on_target) hal.mmio.FreeRunningCounter(.{
    .value = chip.SYST_CVR,
    .ticks_hz = mck_hz,
    .bits = systick_bits,
    .counts_down = true,
}) else hal.fake.Counter(mck_hz, systick_bits);

/// The host stand-in for `D1`'s pad.
///
/// A pad's level is set by the pin's driver, not by the load -- exactly what
/// rung 2 checks, and exactly why it is blind to an open circuit. So on the
/// host the pad is a wire from `D1`'s fake output: it reads whatever `D1` is
/// driven to, with no scripting. `stuck` overrides it, to model a pin whose
/// pad does not follow its driver (shorted, or a dead output stage) -- the one
/// fault rung 2 exists to catch.
pub const PadWire = struct {
    /// `D1`'s fake output. Connect it after the blinker is in its final place.
    driver: ?*const hal.fake.Output = null,

    /// When set, the pad reads this whatever `D1` is driven to.
    stuck: ?hal.Level = null,

    pub fn read(self: *const PadWire) hal.Level {
        if (self.stuck) |level| return level;
        const driver = self.driver orelse
            @panic("board.PadWire: connect `driver` to D1's fake output before stepping");
        return driver.driven();
    }
};

comptime {
    // SysTick reloads at exactly the width the logic's clock assumes, or its
    // reading is not a clock: `FreeRunningCounter`'s `counts_down` precondition.
    if (chip.SYST_RVR_MAX != hal.Clock(Clock).ticks_max) {
        @compileError("SysTick must reload at the full counter width the blink logic assumes");
    }
}
