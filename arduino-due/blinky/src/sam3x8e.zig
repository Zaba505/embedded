//! The SAM3X8E registers this firmware touches -- addresses only, no pin facts.
//!
//! Every address below was taken from the Atmel CMSIS headers in
//! arduino/ArduinoCore-sam (system/CMSIS/Device/ATMEL/sam3xa/include/instance/)
//! rather than from memory; a wrong address here is a silent no-op on real
//! silicon, not a build error.
//!
//! Which bit of which port is which LED is NOT here. That is a fact about the
//! board's wiring, fixed by the committed schematic, and it lives in
//! `board.zig` next to the rest of what the schematic decided. This file only
//! says where the chip's registers are.

// --- Watchdog -------------------------------------------------------------
// The SAM3X8E watchdog is ENABLED out of reset with a ~16 s timeout, and
// WDT_MR is write-once: whatever is written first sticks until the next reset.
pub const WDT_MR: *volatile u32 = @ptrFromInt(0x400E1A54);
pub const WDT_MR_WDDIS: u32 = 1 << 15;

// --- Power Management Controller ------------------------------------------
// PIO writes are silently dropped while the controller's peripheral clock is
// gated, so every controller used has to be clocked first.
pub const PMC_PCER0: *volatile u32 = @ptrFromInt(0x400E0610);
pub const ID_PIOA: u5 = 11;
pub const ID_PIOB: u5 = 12;
pub const ID_PIOD: u5 = 14;

// --- Parallel I/O controllers ---------------------------------------------
// Base addresses: PIOA 0x400E0E00, PIOB 0x400E1000, PIOD 0x400E1400.
// Register offsets from the CMSIS `Pio` struct: PER 0x00, OER 0x10, ODR 0x14,
// SODR 0x30, CODR 0x34, ODSR 0x38, PDSR 0x3C.

pub const PIOA_PER: *volatile u32 = @ptrFromInt(0x400E0E00);
pub const PIOA_ODR: *volatile u32 = @ptrFromInt(0x400E0E14);
pub const PIOA_PDSR: *volatile u32 = @ptrFromInt(0x400E0E3C);

pub const PIOB_PER: *volatile u32 = @ptrFromInt(0x400E1000);
pub const PIOB_OER: *volatile u32 = @ptrFromInt(0x400E1010);
pub const PIOB_SODR: *volatile u32 = @ptrFromInt(0x400E1030);
pub const PIOB_CODR: *volatile u32 = @ptrFromInt(0x400E1034);
/// New with issue #42, and the one register the firmware had never read: the
/// fault lamp's output-data status, needed for its `driven()` readback once
/// `D2` goes through the seam. `REG_PIOB_ODSR (*(RwReg*)0x400E1038U)` in
/// instance_piob.h.
pub const PIOB_ODSR: *volatile u32 = @ptrFromInt(0x400E1038);

pub const PIOD_PER: *volatile u32 = @ptrFromInt(0x400E1400);
pub const PIOD_OER: *volatile u32 = @ptrFromInt(0x400E1410);
pub const PIOD_SODR: *volatile u32 = @ptrFromInt(0x400E1430);
pub const PIOD_CODR: *volatile u32 = @ptrFromInt(0x400E1434);
pub const PIOD_ODSR: *volatile u32 = @ptrFromInt(0x400E1438);
pub const PIOD_PDSR: *volatile u32 = @ptrFromInt(0x400E143C);

// --- SysTick (ARMv7-M core peripheral) ------------------------------------
pub const SYST_CSR: *volatile u32 = @ptrFromInt(0xE000E010);
pub const SYST_RVR: *volatile u32 = @ptrFromInt(0xE000E014);
pub const SYST_CVR: *volatile u32 = @ptrFromInt(0xE000E018);

pub const SYST_CSR_ENABLE: u32 = 1 << 0;
pub const SYST_CSR_CLKSOURCE: u32 = 1 << 2; // 1 = processor clock, 0 = MCK/8

/// The widest reload SysTick accepts: its counter is 24 bits.
pub const SYST_RVR_MAX: u32 = 0xFF_FFFF;
