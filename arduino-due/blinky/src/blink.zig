//! Blink `D1` at 1 Hz and check, after every commanded transition, that the
//! load actually followed -- as a state machine that never blocks, written
//! against `lib/hal` so the same source runs on the board and on the host.
//!
//! WHAT IS ON WHICH SIDE OF THE SEAM. Everything in this file is steady-state:
//! drive the LED, read it back, sample the sense, read the clock, light the
//! lamp. It names no register and no pin. Bring-up -- the watchdog, the PIO
//! clocks, muxing the pins, programming SysTick -- happens once, is intensely
//! chip-specific, and stays in `main.zig` as direct pokes. Which backends this
//! is bound to is `board.zig`'s business, decided by `builtin.os.tag`.
//!
//! WHY THIS FIRMWARE EARNS THE SEAM. Issue #44 gave the blinky state worth
//! being wrong about -- a commanded level, a sensed level, a settle deadline
//! and a mismatch score, checked against each other. Written directly against
//! registers that logic could only be tested by hand on a board. Behind the
//! seam it is the host tests at the bottom of this file.
//!
//! WHY IT NEVER BLOCKS. Every wait is a deadline checked against the clock on
//! the next `step()`, so the caller's loop is the only loop. On the board that
//! is a poll loop in `main()`; on the host it is a test advancing a fake
//! counter, which is what makes 2.5 s of modelled blinking a microsecond of
//! test. It is also why nothing the sense reports can extend a wait: "spin
//! until the sense agrees" would hang on exactly the failure being detected.

const std = @import("std");
const hal = @import("hal");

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

/// Where in a half period the machine is.
pub const Phase = enum(u8) {
    /// Waiting for the next half-period boundary.
    waiting,
    /// A transition was commanded; waiting out the settle window and taking
    /// the samples that close it.
    settling,
};

/// The blink-and-verify machine, bound to `Hw`: a namespace declaring the
/// backend types `Led`, `LedPad`, `Sense`, `Lamp` and `Clock` -- `board.zig`.
pub fn Blinker(comptime Hw: type) type {
    return struct {
        const Self = @This();

        pub const Clock = hal.Clock(Hw.Clock);

        /// 500 ms high + 500 ms low = 1 Hz. `ticks_for_ms` range-checks this at
        /// comptime against HALF the 24-bit counter's range -- the ceiling a
        /// wrapping elapsed-time comparison actually has, and a stricter one
        /// than the 24-bit reload limit the old periodic SysTick lived under.
        pub const half_period_ticks: u32 = Clock.ticks_for_ms(500);

        // --- The settle window --------------------------------------------
        // After a commanded transition the sense does not respond instantly,
        // so the firmware must wait before it is entitled to judge. The wait
        // is BOUNDED BY A COUNTER, never by the sense. resource-budget.md §3
        // derives the floor (3 us, from the sense node's RC) and the ceiling
        // (the half period); 1 ms sits ~330x above one and 500x below the other.
        pub const settle_ticks: u32 = Clock.ticks_for_ms(1);
        const ticks_per_us: u32 = Clock.ticks_hz / 1_000_000;
        pub const settle_floor_ticks: u32 = 3 * ticks_per_us;

        /// Three spaced samples, which must agree unanimously. One would be
        /// electrically sufficient; three catch a node that is oscillating or
        /// floating rather than settled -- a partly connected breadboard.
        pub const sample_count: u32 = 3;
        pub const sample_gap_ticks: u32 = 1 * ticks_per_us;

        // How a SUSTAINED mismatch is recognised: a leaky bucket, because a
        // dead load disagrees only on the ON transitions and agrees on every
        // OFF one, so a consecutive-mismatch count never exceeds one and could
        // never fire. fault-response-policy.md, field 5, has the argument.
        pub const mismatch_weight: u32 = 2;
        pub const agreement_credit: u32 = 1;
        pub const fault_score: u32 = 4;

        comptime {
            if (ticks_per_us == 0) {
                @compileError("the clock is slower than 1 MHz, so a microsecond gap rounds " ++
                    "to 0 ticks");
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
                @compileError("settle window plus sample gaps does not fit inside the " ++
                    "500 ms half period");
            }
        }

        /// The backend instances to bind. Every field defaults, so the board
        /// passes `.{}` -- its memory-mapped backends are zero-sized -- and a
        /// test overrides only what it needs, such as where the clock starts.
        pub const Backends = struct {
            led: Hw.Led = .{},
            pad: Hw.LedPad = .{},
            sense: Hw.Sense = .{},
            lamp: Hw.Lamp = .{},
            clock: Hw.Clock = .{},
        };

        led: hal.DigitalOut(Hw.Led),
        pad: hal.DigitalIn(Hw.LedPad),
        sense: hal.DigitalIn(Hw.Sense),
        lamp: hal.DigitalOut(Hw.Lamp),
        clock: Clock,

        /// The state worth reading after a halt.
        load: *volatile LoadState,

        /// When the current half period began. Advanced by exactly one half
        /// period per transition, never re-read from the clock, so the ~1 ms
        /// of verification each transition costs does not accumulate into the
        /// blink.
        due_at: u32,

        phase: Phase = .waiting,
        samples_taken: u32 = 0,
        agreed: bool = true,

        /// Start the machine with `D1` dark and the first transition one half
        /// period from now. On the board, the pins must already be brought up.
        pub fn init(load: *volatile LoadState, backends: Backends) Self {
            var self: Self = .{
                .led = .init(backends.led),
                .pad = .init(backends.pad),
                .sense = .init(backends.sense),
                .lamp = .init(backends.lamp),
                .clock = .init(backends.clock),
                .load = load,
                .due_at = 0,
            };
            load.* = .{};
            const now = self.clock.ticks();
            load.commanded_at = now;
            self.due_at = now;
            return self;
        }

        /// Do whatever is due, and return.
        ///
        /// On a fault the load is already in its safe state and `D2` is lit
        /// when this returns; what to do next -- halt -- is the caller's policy,
        /// as `lib/hal` leaves it.
        pub fn step(self: *Self) Fault!void {
            switch (self.phase) {
                .waiting => if (self.clock.elapsed_since(self.due_at) >= half_period_ticks) {
                    self.due_at = (self.due_at +% half_period_ticks) & Clock.ticks_max;
                    try self.command();
                },
                .settling => {
                    const due = settle_ticks + self.samples_taken * sample_gap_ticks;
                    if (self.clock.elapsed_since(self.load.commanded_at) >= due) try self.sample();
                },
            }
        }

        /// Drive the load to the opposite level, then climb the two free rungs.
        fn command(self: *Self) Fault!void {
            const on = self.load.commanded == 0;
            self.load.commanded = @intFromBool(on);
            self.led.write(hal.Level.of(on));

            // The readbacks below compare BOOLS -- `is_high() != on` -- and not
            // two `hal.Level`s, and that is load-bearing in the same way
            // `Level`'s u8 tag is. Written as `driven() != level`, LLVM
            // canonicalized each test into `on == (bit ^ 1)`: an EOR against a
            // register holding 1, then a separate CMP, where the bool form
            // folds into one TEQ. Two bytes per rung, four in all -- the whole
            // of what the seam first cost this firmware, measured by
            // disassembling both images (resource-budget.md §1). Comparing in
            // bool space removes it and costs no clarity.

            // Rung 1: the output register accepted the write. Free, and it is
            // the one check that catches an unclocked PIO controller.
            if (self.led.driven().is_high() != on) return self.fail(error.OutputNotLatched);

            // Rung 2: the pad reached the commanded level. Also free, and blind
            // to an open circuit: the pad's level is set by the driver, not the
            // load.
            if (self.pad.read().is_high() != on) return self.fail(error.PadNotDriven);

            // Rung 3 needs the load to settle first: open the window.
            self.load.commanded_at = self.clock.ticks();
            self.phase = .settling;
            self.samples_taken = 0;
            self.agreed = true;
        }

        /// Take one sample of the sense, and judge once the last one is in.
        fn sample(self: *Self) Fault!void {
            const conducting = self.sense.is_active(); // polarity applied by the backend
            self.load.sensed = @intFromBool(conducting);
            if (conducting != (self.load.commanded != 0)) self.agreed = false;

            self.samples_taken += 1;
            if (self.samples_taken < sample_count) return;
            self.phase = .waiting;

            const score = self.load.mismatch_score;
            if (self.agreed) {
                // Saturating, because u32 would wrap to ~4 billion and read as a
                // fault.
                self.load.mismatch_score = if (score > agreement_credit)
                    score - agreement_credit
                else
                    0;
            } else {
                self.load.mismatch_score = score + mismatch_weight;
                if (self.load.mismatch_score >= fault_score) {
                    return self.fail(error.LoadNotFollowing);
                }
            }
        }

        /// Safe state first, then report: drive `D1` low so the picture is
        /// single-valued, then light `D2`. Returns `fault` for the caller to
        /// act on. fault-response-policy.md, fields 3 and 7, has the reasoning.
        fn fail(self: *Self, fault: Fault) Fault {
            self.led.drive_low();
            self.lamp.drive_high();
            return fault;
        }
    };
}

// --- Tests ----------------------------------------------------------------
// Run on the host (`zig build test`, and the shared host-test gate), with
// `board.zig` resolving every backend to a `hal.fake` stand-in. The SAME
// `Blinker(board)` type the firmware instantiates -- only the backends differ.
//
// What these prove is the logic: the cadence, the closed-loop proposition #44
// made untestable, the leaky bucket, the fault response's end state. What they
// cannot prove is anything the hardware decides -- that 0x400E1438 is PIOD's
// ODSR, that Q1 saturates, that the RC oscillator is near 4 MHz. Those are
// proven by flashing the board and pulling D1's jumper (README, "Fault
// injection, by hand"), and docs/host-testing.md draws the same line.
//
// Not tested here: rung 1 (`OutputNotLatched`). `hal.fake.Output` always takes
// the write, so a host cannot model an unclocked PIO controller -- which is the
// point of that rung: it exists for a failure only silicon can have.

const testing = std.testing;
const builtin = @import("builtin");
const board = @import("board.zig");
const Board = Blinker(board);

/// A blinker booted on the host, with `D1`'s pad wired to its driver.
fn boot(b: *Board, state: *LoadState, backends: Board.Backends) void {
    b.* = Board.init(state, backends);
    b.pad.backend.driver = &b.led.backend;
}

/// What a healthy board's load does: it follows its driver, well inside the
/// settle window.
fn load_follows(b: *Board) void {
    b.sense.backend.level = b.led.driven();
}

test "this is a host build, bound to the fakes" {
    try testing.expect(!board.on_target);
    try testing.expect(builtin.cpu.arch != .thumb);
}

test "the LED transitions exactly once per 500 ms of modelled time" {
    var state: LoadState = .{};
    var b: Board = undefined;
    boot(&b, &state, .{});

    // Five seconds, one step per modelled millisecond, as the board's poll loop
    // would -- only far coarser than it, which the logic must not care about.
    for (1..5_001) |ms| {
        b.clock.backend.advance_ms(1);
        try b.step();
        load_follows(&b);
        try testing.expectEqual(@as(u32, @intCast(ms / 500)), b.led.backend.transitions);
    }
    try testing.expectEqual(@as(u32, 10), b.led.backend.writes); // no redundant writes
    try testing.expectEqual(@as(u32, 0), state.mismatch_score);
    try testing.expectEqual(hal.Level.low, b.lamp.driven());
}

test "one commanded transition produces one sensed transition within the settle window" {
    // The closed-loop proposition #44 made untestable off hardware.
    var state: LoadState = .{};
    var b: Board = undefined;
    boot(&b, &state, .{});

    b.clock.backend.advance_ms(500);
    try b.step();
    try testing.expectEqual(@as(u32, 1), b.led.backend.transitions);
    try testing.expectEqual(hal.Level.high, b.led.driven());
    try testing.expectEqual(Phase.settling, b.phase);

    // Halfway through the window the load has not answered yet, and that is
    // not a disagreement: nothing is sampled before the window closes.
    b.clock.backend.advance(Board.settle_ticks / 2);
    try b.step();
    try testing.expectEqual(@as(u32, 0), b.sense.backend.reads);

    // The load answers inside the window...
    b.sense.backend.level = .high;

    // ...and the window closes on the counter, then two more spaced samples.
    b.clock.backend.advance(Board.settle_ticks - Board.settle_ticks / 2);
    try b.step();
    b.clock.backend.advance(Board.sample_gap_ticks);
    try b.step();
    b.clock.backend.advance(Board.sample_gap_ticks);
    try b.step();

    // One commanded transition, one sensed transition, three samples, agreed.
    try testing.expectEqual(@as(u32, 3), b.sense.backend.reads);
    try testing.expectEqual(@as(u32, 1), state.sensed);
    try testing.expectEqual(@as(u32, 0), state.mismatch_score);
    try testing.expectEqual(Phase.waiting, b.phase);
    try testing.expectEqual(@as(u32, 1), b.led.backend.transitions);
}

test "a dead load faults on the fifth transition, about 2.5 s in" {
    // `D1` unplugged or reversed: the sense never conducts. It disagrees on
    // every ON transition and agrees on every OFF one, so the score climbs
    // 2,1,3,2,4 -- the sequence fault-response-policy.md field 5 predicts.
    var state: LoadState = .{};
    var b: Board = undefined;
    boot(&b, &state, .{});

    var scores: [5]u32 = undefined;
    var judged: usize = 0;
    var faulted_at: ?usize = null;
    var result: Fault!void = {};
    for (1..10_001) |ms| {
        b.clock.backend.advance_ms(1);
        const before = b.phase;
        result = b.step();
        if (before == .settling and b.phase == .waiting) {
            // A sixth verdict means the fifth did not trip: fail as a test,
            // not as an out-of-bounds write.
            try testing.expect(judged < scores.len);
            scores[judged] = state.mismatch_score;
            judged += 1;
        }
        if (result) |_| {} else |_| {
            faulted_at = ms;
            break;
        }
    }

    try testing.expectError(error.LoadNotFollowing, result);
    try testing.expectEqualSlices(u32, &.{ 2, 1, 3, 2, 4 }, scores[0..judged]);
    // The fifth transition is at 2500 ms; with one step per millisecond its
    // three samples land at 2501, 2502 and 2503.
    try testing.expectEqual(@as(?usize, 2503), faulted_at);

    // The fault response's end state: load safe, lamp lit, and the post-mortem
    // state saying it was commanding ON and saw nothing.
    try testing.expectEqual(hal.Level.low, b.led.driven());
    try testing.expectEqual(hal.Level.high, b.lamp.driven());
    try testing.expectEqual(@as(u32, 1), state.commanded);
    try testing.expectEqual(@as(u32, 0), state.sensed);
}

test "a single disagreement decays and is forgotten" {
    var state: LoadState = .{};
    var b: Board = undefined;
    boot(&b, &state, .{});

    // The first ON transition's load answers late -- after its window -- and
    // every later one is healthy.
    for (1..3_001) |ms| {
        b.clock.backend.advance_ms(1);
        try b.step();
        if (ms < 500 or ms >= 600) load_follows(&b);
        if (ms == 510) try testing.expectEqual(@as(u32, 2), state.mismatch_score);
        if (ms == 1010) try testing.expectEqual(@as(u32, 1), state.mismatch_score);
        if (ms == 1510) try testing.expectEqual(@as(u32, 0), state.mismatch_score);
    }
    try testing.expectEqual(@as(u32, 0), state.mismatch_score);
    try testing.expectEqual(hal.Level.low, b.lamp.driven());
}

test "a node that wobbles between samples is a disagreement" {
    // Three samples, unanimous or not at all: the partly connected breadboard.
    var state: LoadState = .{};
    var b: Board = undefined;
    boot(&b, &state, .{});

    b.clock.backend.advance_ms(500);
    try b.step();
    const wobble = [_]hal.Level{ .high, .low, .high };
    for (wobble, 0..) |level, i| {
        b.sense.backend.level = level;
        b.clock.backend.advance(if (i == 0) Board.settle_ticks else Board.sample_gap_ticks);
        try b.step();
    }
    try testing.expectEqual(@as(u32, 3), b.sense.backend.reads);
    try testing.expectEqual(Board.mismatch_weight, state.mismatch_score);
}

test "a pad that does not follow its driver faults at the transition" {
    var state: LoadState = .{};
    var b: Board = undefined;
    boot(&b, &state, .{});
    b.pad.backend.stuck = .low;

    b.clock.backend.advance_ms(500);
    try testing.expectError(error.PadNotDriven, b.step());
    try testing.expectEqual(@as(u32, 0), b.sense.backend.reads); // rung 3 never reached
    try testing.expectEqual(hal.Level.low, b.led.driven());
    try testing.expectEqual(hal.Level.high, b.lamp.driven());
}

test "the cadence survives the 24-bit counter wrap" {
    // SysTick wraps every 2^24 ticks -- about 4.2 s at 4 MHz -- so on the board
    // this happens within seconds of power-on. Start a quarter period short of
    // the wrap and cross it.
    var state: LoadState = .{};
    var b: Board = undefined;
    const start = Board.Clock.ticks_max - Board.half_period_ticks / 2;
    boot(&b, &state, .{ .clock = .{ .now = start } });

    for (1..3_001) |ms| {
        b.clock.backend.advance_ms(1);
        try b.step();
        load_follows(&b);
        try testing.expectEqual(@as(u32, @intCast(ms / 500)), b.led.backend.transitions);
    }
    try testing.expect(b.clock.backend.now < start); // it did wrap
    try testing.expectEqual(@as(u32, 0), state.mismatch_score);
}

test "every declaration type-checks" {
    testing.refAllDeclsRecursive(@This());
}
