const std = @import("std");
const pb = @import("proto").pb;
const common = @import("common");
const logic = @import("../../logic.zig");

const event = logic.event;
const messaging = logic.messaging;
const Player = logic.Player;

fn truncateUtf8(s: []const u8, max_bytes: usize) []const u8 {
    if (s.len <= max_bytes) return s;
    var end = max_bytes;
    while (end > 0 and (s[end] & 0xC0) == 0x80) : (end -= 1) {}
    return s[0..end];
}

pub fn onCharBagSetTeamLeader(
    request: messaging.Request(pb.CS_CHAR_BAG_SET_TEAM_LEADER),
    char_bag: Player.Component(.char_bag),
    team_modified_tx: event.Sender(.char_bag_team_modified),
) !void {
    const log = std.log.scoped(.char_bag_set_team_leader);

    if ((request.message.team_type orelse .Main) != .Main)
        return; // 'TEMP' teams are not supported.

    const team_index = std.math.cast(usize, request.message.team_index) orelse {
        log.err("invalid team index: {d}", .{request.message.team_index});
        return;
    };

    if (request.message.leaderid == 0) {
        log.err("invalid leader character object id: 0", .{});
        return;
    }

    const char_index: Player.CharBag.CharIndex = .fromObjectId(
        request.message.leaderid,
    );

    char_bag.data.ensureTeamMember(team_index, char_index) catch |err| switch (err) {
        error.InvalidTeamIndex => {
            log.err(
                "team index is out of range! {d}/{d}",
                .{ team_index, char_bag.data.teams.len },
            );
            return;
        },
        error.NotTeamMember => {
            log.err(
                "character with index {d} is not a member of team {d}",
                .{ @backingInt(char_index), team_index },
            );
            return;
        },
    };

    const leader_index = &char_bag.data.teams.items(.leader_index)[team_index];

    log.info(
        "switching leader for team {d} ({d} -> {d})",
        .{ team_index, leader_index.*, char_index },
    );

    leader_index.* = char_index;

    try team_modified_tx.send(.{
        .team_index = team_index,
        .modification = .set_leader,
    });

    try request.session.send(pb.SC_CHAR_BAG_SET_TEAM_LEADER{
        .team_type = request.message.team_type orelse .Main,
        .team_index = request.message.team_index,
        .leaderid = request.message.leaderid,
        .scope_name = 1,
    });
}

pub fn onCharBagSetTeam(
    request: messaging.Request(pb.CS_CHAR_BAG_SET_TEAM),
    char_bag: Player.Component(.char_bag),
    team_modified_tx: event.Sender(.char_bag_team_modified),
) !void {
    const log = std.log.scoped(.char_bag_set_team);

    const team_index = std.math.cast(usize, request.message.team_index) orelse {
        log.err("invalid team index: {d}", .{request.message.team_index});
        return;
    };

    if (team_index >= char_bag.data.teams.len) {
        log.err("team index is out of range! {d}/{d}", .{ team_index, char_bag.data.teams.len });
        return;
    }

    if (request.message.char_team.items.len > Player.CharBag.Team.slots_count) {
        log.err(
            "char_team exceeds slots count! {d}/{d}",
            .{ request.message.char_team.items.len, Player.CharBag.Team.slots_count },
        );
        return;
    }

    if (request.message.char_team.items.len == 0 and team_index == char_bag.data.meta.curr_team_index) {
        log.err("cannot empty currently active team {d}", .{team_index});
        return;
    }

    var new_char_team: Player.CharBag.Team.SlotArray = @splat(.empty);

    for (request.message.char_team.items, 0..) |char_id, i| {
        if (std.mem.countScalar(u64, request.message.char_team.items, char_id) > 1) {
            log.err("duplicated character id: {d}", .{char_id});
            return;
        }

        if (char_id == 0) {
            log.err("invalid character object id: 0", .{});
            return;
        }

        const char_index: Player.CharBag.CharIndex = .fromObjectId(char_id);
        if (@backingInt(char_index) >= char_bag.data.chars.len) {
            log.err("invalid character object id: {d}", .{char_id});
            return;
        }

        new_char_team[i] = .fromCharIndex(char_index);
    }

    const resolved_leader_id: u64 = if (request.message.char_team.items.len == 0)
        0
    else if (request.message.leader_id != 0 and
        std.mem.findScalar(u64, request.message.char_team.items, request.message.leader_id) != null)
        request.message.leader_id
    else
        request.message.char_team.items[0];

    const teams_slice = char_bag.data.teams.slice();
    teams_slice.items(.char_team)[team_index] = new_char_team;
    if (resolved_leader_id != 0) {
        teams_slice.items(.leader_index)[team_index] = .fromObjectId(resolved_leader_id);
    }

    try team_modified_tx.send(.{
        .team_index = team_index,
        .modification = .set_char_team,
    });

    try request.session.send(pb.SC_CHAR_BAG_SET_TEAM{
        .team_type = .Main,
        .team_index = request.message.team_index,
        .char_team = request.message.char_team,
        .scope_name = 1,
        .leader_id = resolved_leader_id,
    });
}

pub fn onCharBagSetCurrTeamIndex(
    request: messaging.Request(pb.CS_CHAR_BAG_SET_CURR_TEAM_INDEX),
    char_bag: Player.Component(.char_bag),
    team_modified_tx: event.Sender(.char_bag_team_modified),
) !void {
    const log = std.log.scoped(.char_bag_set_curr_team_index);

    const team_index = std.math.cast(usize, request.message.team_index) orelse {
        log.err("invalid team index: {d}", .{request.message.team_index});
        return;
    };

    if (team_index >= char_bag.data.teams.len) {
        log.err("team index is out of range! {d}/{d}", .{ team_index, char_bag.data.teams.len });
        return;
    }

    if (!char_bag.data.teamHasMembers(team_index)) {
        log.err("cannot deploy empty team {d}", .{team_index});
        return;
    }

    if (request.message.leader_id != 0) {
        const leader_idx: Player.CharBag.CharIndex = .fromObjectId(request.message.leader_id);
        if (char_bag.data.ensureTeamMember(team_index, leader_idx)) |_| {
            char_bag.data.teams.items(.leader_index)[team_index] = leader_idx;
        } else |_| {}
    }

    char_bag.data.meta.curr_team_index = @intCast(team_index);

    try team_modified_tx.send(.{
        .team_index = team_index,
        .modification = .set_char_team,
    });

    try request.session.send(pb.SC_CHAR_BAG_SET_CURR_TEAM_INDEX{
        .curr_team_index = request.message.team_index,
        .scope_name = 1,
    });
}

pub fn onCharBagSetTeamName(
    request: messaging.Request(pb.CS_CHAR_BAG_SET_TEAM_NAME),
    char_bag: Player.Component(.char_bag),
    team_modified_tx: event.Sender(.char_bag_team_modified),
) !void {
    const log = std.log.scoped(.char_bag_set_team_name);

    const team_index = std.math.cast(usize, request.message.team_index) orelse {
        log.err("invalid team index: {d}", .{request.message.team_index});
        return;
    };

    if (team_index >= char_bag.data.teams.len) {
        log.err("team index is out of range! {d}/{d}", .{ team_index, char_bag.data.teams.len });
        return;
    }

    const clipped = truncateUtf8(request.message.team_name, common.mem.LimitedString(15).max_length);
    char_bag.data.teams.items(.name)[team_index].set(clipped) catch return;

    try team_modified_tx.send(.{
        .team_index = team_index,
        .modification = .set_name,
    });

    try request.session.send(pb.SC_CHAR_BAG_SET_TEAM_NAME{
        .team_index = request.message.team_index,
        .team_name = clipped,
        .scope_name = 1,
    });
}

pub fn onCharBagTeamChangeFinish(
    request: messaging.Request(pb.CS_CHAR_BAG_TEAM_CHANGE_FINISH),
) !void {
    _ = request;
}

pub fn onCharBagClientLocalTeamReport(
    request: messaging.Request(pb.CS_CHAR_BAG_CLIENT_LOCAL_TEAM_REPORT),
) !void {
    _ = request;
}
