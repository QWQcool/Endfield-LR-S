const std = @import("std");
const routes = @import("../routes.zig");
const http = @import("../http.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;
const Request = std.http.Server.Request;

pub fn getOnlineAppVersion(io: Io, gpa: Allocator, request: *Request) routes.Error!void {
    _ = io;
    _ = gpa;

    try http.sendResponse(request, OnlineAppVersionResponse{
        .action = 0,
        .version = "1.7.2",
        .request_version = "1.7.2",
        .pkg = .{
            .packs = &.{},
            .total_size = 0,
            .file_path = "https://beyond.hg-cdn.com/YDUTE5gscDZ229CW/1.7/update/6/6/Windows/1.7.2_0JZrgEJ21r1lBwTl/files",
            .url = "",
            .md5 = "",
            .package_size = "0",
            .file_id = "0",
            .sub_channel = "6",
            .game_files_md5 = "f610574a6888953d6995ccfa790a47e7",
        },
        .patch = null,
        .state = 0,
        .launcher_action = 0,
    }, .{});
}

pub fn getLatestResources(io: Io, gpa: Allocator, request: *Request) routes.Error!void {
    _ = io;
    _ = gpa;

    try http.sendResponse(request, ResVersionData{
        .resources = &.{
            .{
                .name = "main",
                .version = "12026241-3",
                .path = "https://beyond.hg-cdn.com/YDUTE5gscDZ229CW/1.7/resource/Windows/main/12026241-3_JkMXfSGAgGbCb0xz/files",
            },
            .{
                .name = "initial",
                .version = "12026241-3",
                .path = "https://beyond.hg-cdn.com/YDUTE5gscDZ229CW/1.7/resource/Windows/initial/12026241-3_Esxirx0Gs64jnLVR/files",
            },
        },
        .configs = "{\"kick_flag\":true}",
        .res_version = "initial_12026241-3_main_12026241-3",
        .patch_index_path = "",
        .domain = "https://beyond.hg-cdn.com",
    }, .{});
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
