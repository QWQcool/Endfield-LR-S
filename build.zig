const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const common = b.createModule(.{
        .root_source_file = b.path("common/src/root.zig"),
    });

    const lr_proto_gen = b.addExecutable(.{
        .name = "lr_proto_gen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("proto/gen/src/main.zig"),
            .optimize = optimize,
            .target = b.graph.host,
        }),
    });

    const compile_proto = b.addRunArtifact(lr_proto_gen);
    compile_proto.expectExitCode(0);
    const pb_generated = compile_proto.captureStdOut(.{ .basename = "beyond_generated.zig" });

    compile_proto.addFileArg(b.path("proto/pb/endfield.proto"));

    const proto = b.createModule(.{
        .root_source_file = b.path("proto/src/root.zig"),
        .optimize = optimize,
        .target = target,
    });

    proto.addAnonymousImport("beyond_generated", .{ .root_source_file = pb_generated });

    const confsv = b.addExecutable(.{
        .name = "lr-confsv",
        .root_module = b.createModule(.{
            .root_source_file = b.path("confsv/src/main.zig"),
            .imports = &.{.{ .name = "common", .module = common }},
            .target = target,
            .optimize = optimize,
        }),
    });

    const gamesv = b.addExecutable(.{
        .name = "lr-gamesv",
        .root_module = b.createModule(.{
            .root_source_file = b.path("gamesv/src/main.zig"),
            .imports = &.{
                .{ .name = "common", .module = common },
                .{ .name = "proto", .module = proto },
            },
            .target = target,
            .optimize = optimize,
        }),
    });

    gamesv.step.dependOn(&compile_proto.step);

    b.step(
        "run-confsv",
        "run the config server",
    ).dependOn(&b.addRunArtifact(confsv).step);

    b.step(
        "run-gamesv",
        "run the game server",
    ).dependOn(&b.addRunArtifact(gamesv).step);

    b.installArtifact(confsv);
    b.installArtifact(gamesv);
}
