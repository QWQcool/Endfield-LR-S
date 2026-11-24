const ActivityConst = @This();

const std = @import("std");
const pb = @import("proto").pb;
const missions = @import("../../logic/missions.zig");

const Allocator = std.mem.Allocator;

ActivityBenefitsMainlineNormalMissionIds: []const []const u8,

sync_all_mission_msg: pb.SC_SYNC_ALL_MISSION = .init,

pub fn loadSyncAllMission(self: *ActivityConst, arena: Allocator) Allocator.Error!void {
    const mission_ids = self.ActivityBenefitsMainlineNormalMissionIds;

    var msg: pb.SC_SYNC_ALL_MISSION = .init;
    try msg.missions.ensureTotalCapacity(arena, mission_ids.len);

    for (mission_ids) |mission_id| {
        msg.missions.appendAssumeCapacity(.{
            .key = mission_id,
            .value = .{
                .mission_id = mission_id,
                .mission_state = @backingInt(missions.MissionState.completed),
            },
        });
    }

    self.sync_all_mission_msg = msg;
}
