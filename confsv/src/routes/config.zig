const std = @import("std");
const routes = @import("../routes.zig");
const encryption = @import("../encryption.zig");
const http = @import("../http.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;
const Request = std.http.Server.Request;
const Base64Encoder = std.base64.standard.Encoder;

const config_key = [16]u8{ 0x71, 0x99, 0xBC, 0xE9, 0x47, 0xC3, 0xA7, 0xF9, 0x20, 0x27, 0x76, 0xA0, 0x2B, 0x1F, 0x87, 0x64 };

const RemoteGameConfig = enum {
    network_config,
    game_config,
};

pub fn getRemoteGameConfig(io: Io, gpa: Allocator, request: *Request) routes.Error!void {
    var arena_instance = std.heap.ArenaAllocator.init(gpa);
    defer arena_instance.deinit();
    const arena = arena_instance.allocator();

    const config_name = http.getQueryParam(arena, request.head.target, "configName") orelse return error.BadRequest;
    const desired_config: RemoteGameConfig = std.meta.stringToEnum(RemoteGameConfig, config_name) orelse return error.BadRequest;

    const content = switch (desired_config) {
        .game_config => try std.fmt.allocPrint(arena, "{f}", .{std.json.fmt(RemoteGameCfg{
            .enableHotUpdate = false,
            .mockLogin = true,
        }, .{})}),
        .network_config => try std.fmt.allocPrint(arena, "{f}", .{std.json.fmt(RemoteNetworkCfg{
            .u8root = "",
            .netlogurl = "",
            .launcherurl = "https://launcher.gryphline.com",
        }, .{})}),
    };

    const io_source: std.Random.IoSource = .{ .io = io };
    const ciphertext = try encryption.encryptAlloc(arena, io_source.interface(), config_key, content);

    try http.sendResponse(request, ciphertext, .{ .format = .base64 });
}

const RemoteGameCfg = struct {
    enableHotUpdate: bool,
    mockLogin: bool,
};

const RemoteNetworkCfg = struct {
    u8root: []const u8,
    netlogurl: []const u8,
    launcherurl: []const u8,
};
