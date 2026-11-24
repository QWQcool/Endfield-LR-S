const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Session = @import("../../Session.zig");
const Assets = @import("../../Assets.zig");
const missions = @import("../missions.zig");

pub fn syncAllMissions(
    rx: logic.event.Receiver(.login),
    assets: *const Assets,
    session: *Session,
) !void {
    _ = rx;

    try session.send(assets.activity_const.sync_all_mission_msg);
}
