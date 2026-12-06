//! Blink an externally wired LED on PD1 (Arduino Due digital pin 26) at 1 Hz,
//! and *check that it actually lit*.
//!
//! Not the on-board D13 LED, on purpose. An on-board LED blinking is weak
//! evidence that this firmware is doing anything: bootloader activity or a
//! watchdog reset loop makes the board blink by itself, and by eye that is
//! indistinguishable from a correct 1 Hz blink. PD1 has no on-board LED, no
//! boot-time role and no peripheral alternate function, so a steady 1 Hz there
//! can only be this code.
//!
//! This file is bring-up and policy. The blink-and-verify logic is in
//! `blink.zig`; the register addresses are in `sam3x8e.zig`; which pin is which
//! LED is in `board.zig`, copied from the committed schematic.

const std = @import("std");
const start = @import("start.zig");
const chip = @import("sam3x8e.zig");
const board = @import("board.zig");
const blink = @import("blink.zig");

// start.zig is never called from here -- the hardware enters through its vector
// table -- so without this reference nothing would pull it into the binary.
comptime {
    _ = start;
}

/// Replaces Zig's default panic handler, which drags in message formatting and
/// stack-trace walking -- hundreds of kilobytes that will not fit in 256K of
/// flash, for output nothing here could display anyway.
///
/// Halting rather than resetting is the same choice start.zig makes for faults:
/// a reset loop is precisely the false positive this project exists to rule
/// out, so a panic must stop the LED, never restart it.
pub fn panic(
    msg: []const u8,
    error_return_trace: ?*std.builtin.StackTrace,
    ret_addr: ?usize,
) noreturn {
    _ = msg;
    _ = error_return_trace;
    _ = ret_addr;
    while (true) {}
}

var load_state: blink.LoadState = .{};

pub fn main() noreturn {
    // --- Bring-up: direct pokes, in this order, once ---------------------

    // The watchdog is enabled out of reset and WDT_MR is write-once, so
    // disabling it has to be the very first thing that happens.
    chip.WDT_MR.* = chip.WDT_MR_WDDIS;

    // Three PIO controllers, not one: the load, the sense input and the fault
    // lamp are on three different ones, and a missing clock here fails
    // silently rather than loudly.
    chip.PMC_PCER0.* = (@as(u32, 1) << chip.ID_PIOA) |
        (@as(u32, 1) << chip.ID_PIOB) |
        (@as(u32, 1) << chip.ID_PIOD);

    // The load: claim PD1 from the peripheral mux and drive it out.
    chip.PIOD_PER.* = board.led_mask;
    chip.PIOD_OER.* = board.led_mask;

    // The fault lamp: driven LOW before the output driver is enabled, so a
    // board coming up cannot flash a fault it has not detected.
    chip.PIOB_CODR.* = board.lamp_mask;
    chip.PIOB_PER.* = board.lamp_mask;
    chip.PIOB_OER.* = board.lamp_mask;

    // The sense: claim PA15 and explicitly disable its output driver. Its
    // internal pull-up is left in the enabled state it powers up in; `R3` also
    // pulls the node up, so the design does not depend on it either way.
    chip.PIOA_PER.* = board.sense_mask;
    chip.PIOA_ODR.* = board.sense_mask;

    // SysTick as a free-running clock: reload at the counter's full width, so
    // the value read back advances by one per tick modulo 2^24 and never jumps.
    // Its interrupt (TICKINT) stays disabled; the time is polled.
    chip.SYST_RVR.* = chip.SYST_RVR_MAX;
    chip.SYST_CVR.* = 0; // any write clears the counter and COUNTFLAG
    chip.SYST_CSR.* = chip.SYST_CSR_ENABLE | chip.SYST_CSR_CLKSOURCE;

    // --- Steady state ------------------------------------------------------

    var blinker = blink.Blinker.init(&load_state);
    while (true) {
        blinker.step() catch halt();
    }
}

/// The detected-fault response, after `blink` has already driven the safe
/// state and lit `D2`: stop, and latch. Nothing polls for the fault clearing,
/// so a board that recovered silently cannot erase its own evidence.
/// fault-response-policy.md, field 3.
fn halt() noreturn {
    while (true) {}
}

comptime {
    // The clock the logic times itself with only works if SysTick reloads at
    // exactly the width the logic assumes.
    if (chip.SYST_RVR_MAX != (@as(u32, 1) << board.systick_bits) - 1) {
        @compileError("SysTick must reload at the full counter width the blink logic assumes");
    }
}
