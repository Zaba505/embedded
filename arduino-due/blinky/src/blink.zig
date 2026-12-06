//! Blink `D1` at 1 Hz and check, after every commanded transition, that the
//! load actually followed -- as a state machine that never blocks.
//!
//! INTERMEDIATE, DIRECT-REGISTER VERSION (issue #42). This is the new timing
//! and the new non-blocking structure with the I/O still written as register
//! pokes, committed on its own so that its `.text` can be measured: the
//! difference between this and the 540 B before it is what the algorithm
//! costs, and the difference between this and the seam version that replaces
//! it is what the seam costs. The seam version is the one that ships.

const chip = @import("sam3x8e.zig");
const board = @import("board.zig");

/// Why the firmware stopped. Each is one rung of the schematic's ladder of
/// what "verify" can mean, cheapest first.
pub const Fault = error{
    /// Rung 1: the output register did not take the write.
    OutputNotLatched,
    /// Rung 2: the pad did not reach the commanded level.
    PadNotDriven,
    /// Rung 3: the current sense disagreed, persistently, with what was
    /// commanded -- the load is open, reversed or dead.
    LoadNotFollowing,
};

/// What the firmware believes about the load, held explicitly rather than
/// inferred from where control flow happens to be.
///
/// Reached through a `volatile` pointer on purpose, and that is a design
/// decision rather than a workaround: the fault response is a halt, and the
/// fault response policy sends you to an SWD probe to find out *why* the board
/// stopped. State the optimiser had kept in registers would not survive to be
/// read. This is the only RAM this firmware uses.
pub const LoadState = extern struct {
    /// The level last driven onto PD1. 1 = commanded lit.
    commanded: u32 = 0,
    /// The level last read back from the sense. 1 = D1 conducting.
    sensed: u32 = 0,
    /// The clock reading at which the last settle window opened, i.e. just
    /// after the last transition was commanded and read back. The window
    /// closes `settle_ticks` later; after a halt, `now - commanded_at` says
    /// how far through it the verdict was reached.
    commanded_at: u32 = 0,
    /// Leaky-bucket score over disagreeing transitions. `fault_score` trips.
    mismatch_score: u32 = 0,
};

const ticks_max: u32 = (@as(u32, 1) << board.systick_bits) - 1;
const ticks_hz: u32 = board.mck_hz;

/// SysTick reloaded at its full 24-bit width, read as an up-counting clock.
/// A down-counter subtracted from its full range advances by one per tick and
/// wraps at the same modulus.
fn ticks() u32 {
    return ticks_max - (chip.SYST_CVR.* & ticks_max);
}

/// Ticks since the reading `start`, correct across a wrap.
fn elapsedSince(start: u32) u32 {
    return (ticks() -% start) & ticks_max;
}

/// 500 ms high + 500 ms low = 1 Hz.
pub const half_period_ticks: u32 = ticks_hz / 2;

// --- The settle window ----------------------------------------------------
// After a commanded transition the sense does not respond instantly, so the
// firmware must wait before it is entitled to judge. The wait is BOUNDED BY A
// COUNTER, never by the sense. See resource-budget.md §3 for the floor (3 us,
// from the sense node's RC) and the ceiling (the half period).
pub const settle_ticks: u32 = ticks_hz / 1000; // 1 ms
const ticks_per_us: u32 = ticks_hz / 1_000_000;
pub const settle_floor_ticks: u32 = 3 * ticks_per_us;

/// Three spaced samples, which must agree unanimously. One would be
/// electrically sufficient; three catch a node that is oscillating or floating
/// rather than settled, which is what a partly connected breadboard looks like.
pub const sample_count: u32 = 3;
pub const sample_gap_ticks: u32 = 1 * ticks_per_us;

// How a SUSTAINED mismatch is recognised: a leaky bucket, because a dead load
// disagrees only on the ON transitions and agrees on every OFF one, so a
// consecutive-mismatch count never exceeds one. fault-response-policy.md,
// field 5, has the whole argument.
pub const mismatch_weight: u32 = 2;
pub const agreement_credit: u32 = 1;
pub const fault_score: u32 = 4;

comptime {
    if (ticks_per_us == 0) {
        @compileError("the clock is slower than 1 MHz, so a microsecond gap rounds to 0 ticks");
    }
    if (half_period_ticks > (ticks_max + 1) / 2) {
        @compileError("the half period is past half the counter's range, so it cannot be " ++
            "told apart from a wrap");
    }
    if (mismatch_weight <= agreement_credit) {
        @compileError("a sustained fault must gain more than a good transition " ++
            "forgives, or the score can never reach fault_score");
    }
    if (fault_score <= mismatch_weight) {
        @compileError("fault_score at or below mismatch_weight makes a single " ++
            "disagreement fatal; that is not a *sustained* mismatch");
    }
    if (settle_ticks < settle_floor_ticks) {
        @compileError("settle window is below the sense node's RC response " ++
            "floor; see resource-budget.md §3");
    }
    if (settle_ticks + (sample_count - 1) * sample_gap_ticks >= half_period_ticks) {
        @compileError("settle window plus sample gaps does not fit inside the 500 ms half period");
    }
}

/// Where in a half period the machine is.
pub const Phase = enum(u8) {
    /// Waiting for the next half-period boundary.
    waiting,
    /// A transition was commanded; waiting out the settle window and taking
    /// the samples that close it.
    settling,
};

pub const Blinker = struct {
    const Self = @This();

    /// The state worth reading after a halt.
    load: *volatile LoadState,

    /// When the current half period began. Advanced by exactly one half
    /// period per transition, never re-read from the clock, so the ~1 ms of
    /// verification each transition costs does not accumulate into the blink.
    due_at: u32,

    phase: Phase = .waiting,
    samples_taken: u32 = 0,
    agreed: bool = true,

    /// Start the machine with `D1` dark and the first transition one half
    /// period from now. The pins must already be brought up.
    pub fn init(load: *volatile LoadState) Self {
        load.* = .{};
        const now = ticks();
        load.commanded_at = now;
        return .{ .load = load, .due_at = now };
    }

    /// Do whatever is due, and return. Never blocks: every wait is a deadline
    /// checked against the clock on the next call, so the caller's loop is the
    /// only loop, and nothing the sense reports can extend a wait.
    ///
    /// On a fault the load is already in its safe state and `D2` is lit when
    /// this returns; what to do next -- halt -- is the caller's policy.
    pub fn step(self: *Self) Fault!void {
        switch (self.phase) {
            .waiting => if (elapsedSince(self.due_at) >= half_period_ticks) {
                self.due_at = (self.due_at +% half_period_ticks) & ticks_max;
                try self.command();
            },
            .settling => {
                const due = settle_ticks + self.samples_taken * sample_gap_ticks;
                if (elapsedSince(self.load.commanded_at) >= due) try self.sample();
            },
        }
    }

    /// Drive the load to the opposite level, then climb the two free rungs.
    fn command(self: *Self) Fault!void {
        const on = self.load.commanded == 0;
        self.load.commanded = @intFromBool(on);
        if (on) chip.PIOD_SODR.* = board.led_mask else chip.PIOD_CODR.* = board.led_mask;

        // Rung 1: the output register accepted the write. Free, and it is the
        // one check that catches an unclocked PIO controller.
        if ((chip.PIOD_ODSR.* & board.led_mask != 0) != on) return self.fail(error.OutputNotLatched);

        // Rung 2: the pad reached the commanded level. Also free, and blind to
        // an open circuit: the pad's level is set by the driver, not the load.
        if ((chip.PIOD_PDSR.* & board.led_mask != 0) != on) return self.fail(error.PadNotDriven);

        // Rung 3 needs the load to settle first: open the window.
        self.load.commanded_at = ticks();
        self.phase = .settling;
        self.samples_taken = 0;
        self.agreed = true;
    }

    /// Take one sample of the sense, and judge once the last one is in.
    fn sample(self: *Self) Fault!void {
        const conducting = chip.PIOA_PDSR.* & board.sense_mask == 0; // ACTIVE LOW
        self.load.sensed = @intFromBool(conducting);
        if (conducting != (self.load.commanded != 0)) self.agreed = false;

        self.samples_taken += 1;
        if (self.samples_taken < sample_count) return;
        self.phase = .waiting;

        const score = self.load.mismatch_score;
        if (self.agreed) {
            // Saturating, because u32 would wrap to ~4 billion and read as a fault.
            self.load.mismatch_score = if (score > agreement_credit) score - agreement_credit else 0;
        } else {
            self.load.mismatch_score = score + mismatch_weight;
            if (self.load.mismatch_score >= fault_score) return self.fail(error.LoadNotFollowing);
        }
    }

    /// Safe state first, then report: drive `D1` low so the picture is
    /// single-valued, then light `D2`. Returns `fault` for the caller to act on.
    /// fault-response-policy.md, fields 3 and 7, has the reasoning.
    fn fail(self: *Self, fault: Fault) Fault {
        _ = self;
        chip.PIOD_CODR.* = board.led_mask;
        chip.PIOB_SODR.* = board.lamp_mask;
        return fault;
    }
};
