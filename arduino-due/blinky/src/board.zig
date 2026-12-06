//! The board: what the committed schematic decided, as data.
//!
//! hardware/due-blinky.kicad_sch is the source of truth for every fact here --
//! which pin drives which LED, which way the sense input is polarized, what the
//! clock runs at. Nothing in this file is chosen by the firmware; it is copied
//! from the diagram so the rest of the code can name a pin by what it IS rather
//! than by an open-coded `1 << 26`.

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
