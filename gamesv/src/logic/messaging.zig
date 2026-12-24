const std = @import("std");
const proto = @import("proto");
const logic = @import("../logic.zig");
const network = @import("../network.zig");
const Session = @import("../Session.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;

const log = std.log.scoped(.messaging);
const meta = std.meta;

const namespaces = &.{
    @import("messaging/player.zig"),
    @import("messaging/scene.zig"),
    @import("messaging/char_bag.zig"),
    @import("messaging/friend_chat.zig"),
    @import("messaging/teleport.zig"),
    @import("messaging/gacha.zig"),
};

pub fn Request(comptime CSType: type) type {
    return struct {
        pub const CSMessage = CSType;

        message: *const CSMessage,
        session: *Session,
    };
}

const MsgID = blk: {
    @setEvalBranchQuota(20000);
    var msg_types: []const type = &.{};

    for (namespaces) |namespace| {
        for (@typeInfo(namespace).@"struct".decl_names) |decl_name| {
            const decl = @field(namespace, decl_name);
            const fn_info = switch (@typeInfo(@TypeOf(decl))) {
                .@"fn" => |info| info,
                else => continue,
            };

            if (fn_info.param_types.len == 0) continue;
            const Param = fn_info.param_types[0].?;
            if (!@hasDecl(Param, "CSMessage")) continue;

            msg_types = msg_types ++ .{Param.CSMessage};
        }
    }

    var msg_names: [msg_types.len][]const u8 = @splat("");
    var msg_ids: [msg_types.len]i32 = @splat(0);

    for (msg_types, 0..) |CSMsg, i| {
        // Proven to exist by the code above.
        msg_names[i] = CSMsg.message_name;
        msg_ids[i] = @backingInt(proto.messageId(CSMsg));
    }

    break :blk @Enum(i32, .exhaustive, &msg_names, &msg_ids);
};

pub fn process(
    gpa: Allocator,
    world: *logic.World,
    request: *const network.Request,
    session: *Session,
) !void {
    if (request.msgId() == .CsMergeMsg) {
        var arena_state: std.heap.ArenaAllocator = .init(gpa);
        defer arena_state.deinit();
        const arena = arena_state.allocator();

        var body_reader: Io.Reader = .fixed(request.body);
        const merge = proto.decodeMessage(
            &body_reader,
            arena,
            proto.pb.CS_MERGE_MSG,
        ) catch return error.DecodeFailed;
        var reader = std.Io.Reader.fixed(merge.msg);

        while (true) {
            const sub_request = network.Request.read(&reader) catch |err| switch (err) {
                error.EndOfStream => return,
                else => return error.DecodeFailed,
            };

            try processOne(gpa, world, &sub_request, session);
        }
    } else {
        try processOne(gpa, world, request, session);
    }
}

pub fn processOne(
    gpa: Allocator,
    world: *logic.World,
    request: *const network.Request,
    session: *Session,
) !void {
    session.client_seq_id = request.head.up_seqid;

    const recv_msg_id = std.enums.fromInt(MsgID, request.head.msgid) orelse {
        log.warn("no handler for {t}", .{request.msgId()});
        return;
    };

    switch (recv_msg_id) {
        inline else => |msg_id| {
            handler_lookup: inline for (namespaces) |namespace| {
                inline for (@typeInfo(namespace).@"struct".decl_names) |decl_name| {
                    const decl = @field(namespace, decl_name);
                    const fn_info = switch (@typeInfo(@TypeOf(decl))) {
                        .@"fn" => |info| info,
                        else => continue,
                    };

                    if (fn_info.param_types.len == 0) continue;
                    const Param = fn_info.param_types[0].?;
                    if (!@hasDecl(Param, "CSMessage")) continue;

                    if (comptime !std.mem.eql(u8, @tagName(msg_id), Param.CSMessage.message_name))
                        continue;

                    var arena: std.heap.ArenaAllocator = .init(gpa);
                    defer arena.deinit();

                    var queue: logic.event.Queue = .init(arena.allocator());

                    var reader: Io.Reader = .fixed(request.body);
                    var message = proto.decodeMessage(&reader, arena.allocator(), Param.CSMessage) catch
                        return error.DecodeFailed;

                    var handler_args: meta.ArgsTuple(@TypeOf(decl)) = undefined;
                    handler_args[0] = .{
                        .message = &message,
                        .session = world.session,
                    };

                    inline for (fn_info.param_types[1..], 1..) |param_type, i| {
                        handler_args[i] = logic.queries.resolve(param_type.?, world, &queue, gpa, arena.allocator()) catch {
                            log.err("message handler for '{s}' requires an optional component", .{@typeName(Param.CSMessage)});
                            return;
                        };
                    }

                    try @call(.auto, decl, handler_args);
                    try logic.systems.run(world, &queue, gpa, arena.allocator());

                    break :handler_lookup;
                }
            } else comptime unreachable;
        },
    }
}
