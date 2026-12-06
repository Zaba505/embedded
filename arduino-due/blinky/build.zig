const std = @import("std");

pub fn build(b: *std.Build) void {
    // The target is fixed hardware, so it is hardcoded rather than exposed via
    // standardTargetOptions. Consequence worth knowing: the zig Dagger module's
    // --target flag becomes -Dtarget=, which `zig build` would reject as an
    // unknown option. Pass --optimize if you like; never --target.
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabi,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m3 },
    });

    // Deliberately not standardOptimizeOption: given a preferred_optimize_mode
    // it still returns .Debug unless -Drelease is passed, and a Debug build of
    // even this program overflows the 256K rom region by ~35K once Zig links in
    // its panic and formatting machinery. Default to ReleaseSmall and let
    // -Doptimize= (the zig module's --optimize) override it.
    const optimize = b.option(
        std.builtin.OptimizeMode,
        "optimize",
        "Optimization mode (default: ReleaseSmall; Debug does not fit in flash)",
    ) orelse .ReleaseSmall;

    // The seam. Its module declares no target of its own, so it takes the
    // target of whatever imports it: the Cortex-M3 for the firmware below, the
    // host for the tests. That is the whole trick, and it costs nothing here.
    const hal = b.dependency("hal", .{}).module("hal");

    const exe = b.addExecutable(.{
        .name = "blinky.elf",
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        // No OS, no threads: keeps TLS and the threading machinery out entirely.
        .single_threaded = true,
    });
    exe.root_module.addImport("hal", hal);

    exe.setLinkerScript(b.path("link.ld"));

    // There is no _start. Execution begins at the reset vector, and the ELF
    // entry point is set to the same symbol so the header is not misleading.
    exe.entry = .{ .symbol_name = "resetHandler" };

    b.installArtifact(exe);

    // --- test: the blink logic, on the host ------------------------------
    // The same src/blink.zig the firmware runs, built for the machine doing the
    // building -- not even an ARM -- with board.zig's `builtin.os.tag` switch
    // binding it to lib/hal's fake backends instead of the registers. No board,
    // and no change to the logic: that is the seam's thesis, demonstrated on
    // firmware whose correct behaviour is independently known from hardware.
    //
    // Declaring this step is all it takes for the repo's shared host-test gate
    // (`dagger call host-test --source=.`) to pick the project up.
    //
    // Debug, not the firmware's ReleaseSmall: on the host the safety checks are
    // free, and an overflow in the tick arithmetic should fail a test loudly.
    const tests = b.addTest(.{
        .root_source_file = b.path("src/blink.zig"),
        .target = b.graph.host,
        .optimize = .Debug,
    });
    tests.root_module.addImport("hal", hal);

    const test_step = b.step("test", "Run the blink logic's host tests against lib/hal's fakes");
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
