const Session = @This();
const std = @import("std");
const proto = @import("proto");
const logic = @import("logic.zig");
const network = @import("network.zig");
const auth = @import("Session/auth.zig");
const fs = @import("fs.zig");
const Assets = @import("Assets.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;
const Crc32 = std.hash.Crc32;

const pb = proto.pb;
const net = Io.net;

const first_request_timeout: Io.Duration = .fromSeconds(5);
const subsequent_request_timeout: Io.Duration = .fromSeconds(30);
const send_timeout: Io.Duration = .fromSeconds(5);

pub const ConcurrencyAvailability = enum {
    undetermined,
    unavailable,
    available,
};

pub const IoOptions = struct {
    // Indicates whether Io.concurrent() should be considered.
    concurrency: ConcurrencyAvailability,
    // Specifies the preferred system clock.
    preferred_clock: Io.Clock,
};

io: Io,
io_options: IoOptions,
address: Io.net.IpAddress,

writer: *Io.Writer,
client_seq_id: u64 = 0,
server_seq_id: u64 = 0,

pub fn process(
    io: Io,
    gpa: Allocator,
    assets: *const Assets,
    stream: net.Stream,
    options: IoOptions,
    shutdown: ?*Io.Event,
) Io.Cancelable!void {
    const log = std.log.scoped(.net);
    defer stream.close(io);

    log.debug("new connection from '{f}'", .{stream.socket.address});
    defer log.debug("client from '{f}' disconnected", .{stream.socket.address});

    var recv_buffer: [64 * 1024]u8 = undefined;
    var send_buffer: [4 * 1024]u8 = undefined;

    var reader = stream.reader(io, &recv_buffer);
    var writer = stream.writer(io, &send_buffer);

    var session: Session = .{
        .io = io,
        .io_options = options,
        .address = stream.socket.address,

        .writer = &writer.interface,
    };

    var world: ?logic.World = null;
    defer if (world) |*w| w.deinit(gpa);

    var receive_timeout = first_request_timeout;

    while (receiveNetRequest(io, &reader.interface, receive_timeout, options, shutdown)) |request| {
        log.debug("received header: {any}", .{request.head});
        log.debug("received body: {X}", .{request.body});

        if (world) |*w| {
            logic.messaging.process(gpa, w, &request, &session) catch |err| switch (err) {
                error.DecodeFailed => {
                    log.err(
                        "received malformed message of type '{t}' from '{f}', disconnecting",
                        .{ request.msgId(), stream.socket.address },
                    );
                    return;
                },
                error.Canceled, error.WriteFailed, error.OutOfMemory => return,
            };
        } else {
            const result = processFirstRequest(io, gpa, &session, &request) catch |err| switch (err) {
                error.UnexpectedMessage => {
                    log.err(
                        "received unexpected first message '{t}' from '{f}', disconnecting",
                        .{ request.msgId(), stream.socket.address },
                    );
                    return;
                },
                error.DecodeFailed => {
                    log.err(
                        "received malformed login request from '{f}', disconnecting",
                        .{stream.socket.address},
                    );
                    session.sendWithTimeout(pb.SC_NTF_ERROR_CODE{
                        .error_code = @backingInt(pb.CODE.ErrLoginMsgFormatInvalid),
                    }) catch {};
                    return;
                },
                error.LoginFailed => {
                    log.err(
                        "session from '{f}' has failed to login, disconnecting",
                        .{stream.socket.address},
                    );
                    session.sendWithTimeout(pb.SC_NTF_ERROR_CODE{
                        .error_code = @backingInt(pb.CODE.ErrLoginFirstPackage),
                    }) catch {};
                    return;
                },
                error.InvalidVersion => {
                    log.err(
                        "session from '{f}' is using an invalid client version, disconnecting",
                        .{stream.socket.address},
                    );
                    session.sendWithTimeout(pb.SC_NTF_ERROR_CODE{
                        .error_code = @backingInt(pb.CODE.ErrCommonClientVersionNotEqual),
                    }) catch {};
                    return;
                },
                // Regardless which one, the session is invalidated by now.
                error.WriteFailed, error.OutOfMemory => return,
                error.Canceled => |e| return e,
            };

            const player = fs.persistence.loadPlayer(io, gpa, assets, result.uid.view()) catch |err| switch (err) {
                error.Canceled => |e| return e,
                else => |e| {
                    log.err(
                        "failed to load data for player with uid {s}: {t}, disconnecting",
                        .{ result.uid.view(), e },
                    );
                    return;
                },
            };

            log.info(
                "client from '{f}' has successfully logged into account with uid: {s}",
                .{ stream.socket.address, result.uid.view() },
            );

            world = logic.World.init(&session, assets, result.uid, player, io);
            receive_timeout = subsequent_request_timeout;

            logic.systems.triggerEvent(.{ .login = .{} }, &world.?, gpa) catch |err| switch (err) {
                error.Canceled, error.OutOfMemory, error.WriteFailed => return,
            };
        }
    } else |err| switch (err) {
        error.Canceled,
        error.ConcurrencyUnavailable,
        error.ReadFailed,
        error.EndOfStream,
        => {},
        error.ServerShutdown => session.sendWithTimeout(pb.SC_NTF_ERROR_CODE{
            .error_code = @backingInt(pb.CODE.ErrServerClosed),
        }) catch {},
        error.Timeout => log.warn(
            "client from '{f}' timed out",
            .{stream.socket.address},
        ),
        error.HeadDecodeError,
        error.ChecksumMismatch,
        error.InvalidMessageId,
        => |e| log.err(
            "failed to receive request from '{f}': {t}",
            .{ stream.socket.address, e },
        ),
    }
}

const SendWithTimeoutError = SendError || Io.Cancelable || error{Timeout};

pub fn sendWithTimeout(session: *Session, message: anytype) SendWithTimeoutError!void {
    if (session.io_options.concurrency == .undetermined)
        unreachable;

    if (session.io_options.concurrency != .available)
        return session.send(message);

    const prev = session.io.swapCancelProtection(.blocked);
    defer _ = session.io.swapCancelProtection(prev);

    const Event = union(enum) {
        send: SendError!void,
        sleep: Io.Cancelable!void,
    };

    var select: Io.Select(Event) = .init(session.io, &.{});
    defer select.cancelDiscard();

    const Message = @TypeOf(message);

    const SendWrapper = struct {
        fn send(s: *Session, m: Message) SendError!void {
            return s.send(m);
        }
    };

    select.concurrent(.send, SendWrapper.send, .{ session, message }) catch unreachable;
    select.concurrent(.sleep, Io.sleep, .{
        session.io,
        send_timeout,
        session.io_options.preferred_clock,
    }) catch unreachable;

    return switch (try select.await()) {
        .send => |result| result,
        .sleep => |result| {
            try result;
            return error.Timeout;
        },
    };
}

pub const SendError = Io.Writer.Error;

pub fn send(session: *Session, message: anytype) SendError!void {
    var buffer: [128]u8 = undefined;

    var discarding: Io.Writer.Discarding = .init("");
    var hashed: Io.Writer.Hashed(Crc32) = .initHasher(&discarding.writer, .init(), &buffer);
    proto.encodeMessage(&hashed.writer, message) catch unreachable; // Discarding + Hashed can't fail.
    hashed.writer.flush() catch unreachable;

    const head: pb.CSHead = .{
        .msgid = @backingInt(proto.messageId(@TypeOf(message))),
        .up_seqid = session.client_seq_id, // Why? No idea. But FlushSync kills itself if it's not like that
        .down_seqid = session.server_seq_id,
        .total_pack_count = 0,
        .checksum = hashed.hasher.final(),
    };

    const head_size = proto.encodingLength(head);
    const body_size = discarding.fullCount();

    try session.writer.writeInt(u8, @intCast(head_size), .little);
    try session.writer.writeInt(u16, @intCast(body_size), .little);
    try proto.encodeMessage(session.writer, head);
    try proto.encodeMessage(session.writer, message);
    try session.writer.flush();

    session.server_seq_id += 1;
}

fn processFirstRequest(io: Io, gpa: Allocator, session: *Session, request: *const network.Request) !auth.Result {
    if (request.msgId() != .CsLogin)
        return error.UnexpectedMessage;

    var reader: Io.Reader = .fixed(request.body);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    const cs_login = proto.decodeMessage(&reader, arena.allocator(), pb.CS_LOGIN) catch
        return error.DecodeFailed;

    return try auth.processLoginRequest(io, session, &cs_login);
}

const ReceiveError = error{ Timeout, ServerShutdown } ||
    Io.Cancelable || Io.ConcurrentError || network.Request.ReadError;

fn receiveNetRequest(
    io: Io,
    reader: *Io.Reader,
    timeout: Io.Duration,
    options: IoOptions,
    shutdown: ?*Io.Event,
) ReceiveError!network.Request {
    return switch (options.concurrency) {
        .undetermined => unreachable,
        .unavailable => try network.Request.read(reader),
        .available => {
            const Event = union(enum) {
                receive: ReceiveError!network.Request,
                sleep: Io.Cancelable!void,
                shutdown: Io.Cancelable!void,
            };

            var select: Io.Select(Event) = .init(io, &.{});
            defer select.cancelDiscard();

            try select.concurrent(.receive, network.Request.read, .{reader});
            try select.concurrent(.sleep, Io.sleep, .{ io, timeout, options.preferred_clock });
            if (shutdown) |_| {
                try select.concurrent(.shutdown, Io.Event.wait, .{ shutdown.?, io });
            }

            return switch (try select.await()) {
                .receive => |result| try result,
                .sleep => |result| {
                    try result;
                    return error.Timeout;
                },
                .shutdown => |result| {
                    try result;
                    return error.ServerShutdown;
                },
            };
        },
    };
}
