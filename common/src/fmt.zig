pub fn zon(value: anytype) Zon(@TypeOf(value)) {
    return .{ .value = value };
}

fn Zon(comptime T: type) type {
    return struct {
        value: T,

        pub fn format(self: @This(), w: *std.Io.Writer) std.Io.Writer.Error!void {
            try std.zon.stringify.serialize(self.value, .{}, w);
        }
    };
}

const std = @import("std");
