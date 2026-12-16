const std = @import("std");
const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Assets = @import("../../Assets.zig");

const Player = logic.Player;
const messaging = logic.messaging;

pub fn onSceneTeleport(
    request: messaging.Request(pb.CS_SCENE_TELEPORT),
    assets: *const Assets,
    scene: Player.Component(.scene),
    change_scene_tx: logic.event.Sender(.change_scene_begin),
    cur_scene_modified_tx: logic.event.Sender(.current_scene_modified),
) !void {
    const log = std.log.scoped(.scene_teleport);

    const teleport_validation_data = assets.teleport_validation_table.teleportValidationDatas.map.get(request.message.tp_pos_id) orelse {
        log.err("invalid teleport id: {s}", .{request.message.tp_pos_id});
        return;
    };

    scene.data.current.level_id = request.message.scene_num_id;
    scene.data.current.position = .{
        teleport_validation_data.position.x,
        teleport_validation_data.position.y,
        teleport_validation_data.position.z,
    };

    try cur_scene_modified_tx.send(.{});
    try change_scene_tx.send(.{});

    log.info(
        "transitioning to scene '{s}', position: {any}",
        .{ teleport_validation_data.sceneId orelse "invalid", scene.data.current.position },
    );
}
