const std = @import("std");
const routes = @import("../routes.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;
const Request = std.http.Server.Request;

pub fn getOnlineAppVersion(io: Io, gpa: Allocator, request: *Request) routes.Error!void {
    _ = io;
    _ = gpa;

    var response_buffer: [1024]u8 = undefined;
    var body = try request.respondStreaming(&response_buffer, .{});

    const response: OnlineAppVersionResponse = .{
        .action = 0,
        .version = "1.5.3",
        .request_version = "1.5.3",
        .pkg = .{
            .packs = &.{},
            .total_size = 0,
            .file_path = "https://beyond.hg-cdn.com/YDUTE5gscDZ229CW/1.5/update/6/6/Windows/1.5.3_X9dZfixN2KQwWvcQ/files",
            .url = "",
            .md5 = "",
            .package_size = "0",
            .file_id = "0",
            .sub_channel = "6",
            .game_files_md5 = "7293de35f90ebce542a68d076e455309",
        },
        .patch = null,
        .state = 0,
        .launcher_action = 0,
    };

    try body.writer.print("{f}", .{std.json.fmt(response, .{})});
    try body.end();
}

pub fn getLatestResources(io: Io, gpa: Allocator, request: *Request) routes.Error!void {
    _ = io;
    _ = gpa;

    var response_buffer: [1024]u8 = undefined;
    var body = try request.respondStreaming(&response_buffer, .{});

    const response: ResVersionData = .{
        .resources = &.{
            .{
                .name = "main",
                .version = "10506507-7",
                .path = "https://beyond.hg-cdn.com/YDUTE5gscDZ229CW/1.5/resource/Windows/main/10506507-7_Uz5lecCzOCRjqdOq/files",
            },
            .{
                .name = "initial",
                .version = "10506507-7",
                .path = "https://beyond.hg-cdn.com/YDUTE5gscDZ229CW/1.5/resource/Windows/initial/10506507-7_m90UJdvNG9UBgXon/files",
            },
        },
        .configs = "{\"kick_flag\":false}",
        .res_version = "initial_10506507-7_main_10506507-7",
        .patch_index_path = "",
        .domain = "https://beyond.hg-cdn.com",
    };

    try body.writer.print("{f}", .{std.json.fmt(response, .{})});
    try body.end();
}

const OnlineAppVersionResponse = struct {
    action: i32,
    version: []const u8,
    request_version: []const u8,
    pkg: struct {
        packs: []const struct {},
        total_size: u64,
        file_path: []const u8,
        url: []const u8,
        md5: []const u8,
        package_size: []const u8,
        file_id: []const u8,
        sub_channel: []const u8,
        game_files_md5: []const u8,
    },
    patch: ?struct {},
    state: u32,
    launcher_action: u32,
};

const ResVersionData = struct {
    resources: []const struct {
        name: []const u8,
        version: []const u8,
        path: []const u8,
    },
    configs: []const u8,
    res_version: []const u8,
    patch_index_path: []const u8,
    domain: []const u8,
};
