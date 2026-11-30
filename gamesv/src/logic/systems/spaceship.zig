const std = @import("std");
const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Assets = @import("../../Assets.zig");
const Session = @import("../../Session.zig");

const Player = logic.Player;

pub fn syncSpaceship(
    rx: logic.event.Receiver(.login),
    assets: *const Assets,
    session: *Session,
    char_bag: Player.Component(.char_bag),
    arena: logic.Resource.Allocator(.arena),
) !void {
    _ = rx;

    var sync_spaceship_data: pb.SC_SPACESHIP_SYNC = .{
        .assist_data = .init,
        .expedition_data = .init,
    };

    const chars = char_bag.data.chars.slice();
    try sync_spaceship_data.chars.ensureTotalCapacity(arena.interface, chars.len);

    for (0..chars.len) |i| {
        const template_id = assets.numToStr(.char_id, chars.items(.template_id)[i]) orelse continue;

        const char_info: pb.SCD_SPACESHIP_CHAR = .{
            .char_id = template_id,
            .favorability = 1500, // Max trust
        };

        sync_spaceship_data.chars.appendAssumeCapacity(char_info);
    }

    try session.send(sync_spaceship_data);
}
