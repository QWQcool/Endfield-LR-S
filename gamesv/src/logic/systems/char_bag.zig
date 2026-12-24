const std = @import("std");
const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Assets = @import("../../Assets.zig");
const Session = @import("../../Session.zig");

const Player = logic.Player;

pub fn syncCharBag(
    rx: logic.event.Receiver(.login),
    assets: *const Assets,
    session: *Session,
    char_bag: Player.Component(.char_bag),
    arena: logic.Resource.Allocator(.arena),
) !void {
    _ = rx;

    var sync_char_bag: pb.SC_SYNC_CHAR_BAG_INFO = .{
        .curr_team_index = @intCast(char_bag.data.meta.curr_team_index),
        .temp_team_info = .init,
        .scope_name = 1,
        .max_char_team_member_count = comptime @intCast(Player.CharBag.Team.slots_count),
    };

    const teams = char_bag.data.teams.slice();

    try sync_char_bag.team_info.ensureTotalCapacity(arena.interface, teams.len);
    const all_team_slots = try arena.interface.alloc([4]u64, teams.len);

    for (
        0..,
        teams.items(.name),
        teams.items(.char_team),
        teams.items(.leader_index),
    ) |i, name, slots, leader_index| {
        var char_team: std.ArrayList(u64) = .initBuffer(&all_team_slots[i]);

        for (slots) |slot| if (slot != .empty) {
            char_team.appendAssumeCapacity(@backingInt(slot) + 1);
        };

        sync_char_bag.team_info.appendAssumeCapacity(.{
            .team_name = name.view(),
            .char_team = char_team,
            .leaderid = if (char_team.items.len > 0) leader_index.objectId() else 0,
        });
    }

    const chars = char_bag.data.chars.slice();
    try sync_char_bag.char_info.ensureTotalCapacity(arena.interface, chars.len);

    for (0..chars.len) |i| {
        const index: Player.CharBag.CharIndex = @fromBackingInt(@intCast(i));

        const template_id = assets.numToStr(.char_id, chars.items(.template_id)[i]) orelse continue;
        const skills = assets.char_skill_map.map.getPtr(template_id).?;

        const growth = assets.table(.char_growth).get(template_id) orelse continue;
        const talents = chars.items(.talent_nodes)[i];
        const nodes = try unlockedTalentNodes(arena.interface, growth, talents);

        var char_info: pb.CHAR_INFO = .{
            .objid = index.objectId(),
            .templateid = template_id,
            .char_type = .DefaultType,
            .level = chars.items(.level)[i],
            .exp = chars.items(.exp)[i],
            .is_dead = chars.items(.is_dead)[i],
            .weapon_id = chars.items(.weapon_id)[i].instId(),
            .own_time = chars.items(.own_time)[i],
            .equip_medicine_id = chars.items(.equip_medicine_id)[i],
            .potential_level = chars.items(.potential_level)[i],
            .normal_skill = skills.normal_skill,
            .battle_info = .{ .hp = chars.items(.hp)[i], .ultimatesp = chars.items(.ultimate_sp)[i] },
            .skill_info = .{
                .normal_skill = skills.normal_skill,
                .combo_skill = skills.combo_skill,
                .ultimate_skill = skills.ultimate_skill,
                .disp_normal_attack_skill = skills.attack_skill,
            },
            .talent = .{
                .attr_nodes = nodes.attrs,
                .latest_break_node = latestBreakNode(growth, talents.char_break),
                .latest_factory_skill_nodes = nodes.factory_skills,
                .latest_passive_skill_nodes = nodes.passive_skills,
            },
            .battle_mgr_info = .{
                .msg_generation = @truncate(index.objectId()),
                .battle_inst_id = @truncate(index.objectId()),
                .part_inst_info = .{},
            },
            .trial_data = .{},
        };

        try char_info.skill_info.?.level_info.ensureTotalCapacity(arena.interface, skills.all_skills.len);
        for (skills.all_skills) |name| {
            char_info.skill_info.?.level_info.appendAssumeCapacity(.{
                .skill_id = name,
                .skill_max_level = @min(3 + talents.char_break * 3, 12),

                // TODO: Actually store this in save data instead of hardcoding the level
                .skill_level = @min(3 + talents.char_break * 3, 12),
            });
        }

        sync_char_bag.char_info.appendAssumeCapacity(char_info);
    }

    try session.send(sync_char_bag);
}

fn latestBreakNode(growth: Assets.Tables.CharGrowthData, breakStage: u4) []const u8 {
    var best: []const u8 = "";
    var best_stage: u32 = 0;

    for (growth.charBreakCostMap) |pair| {
        const node = pair.Value;
        if (node.nodeType != .char_break) continue;

        const stage: u32 = @intCast(node.breakStage);
        if (stage <= breakStage and stage > best_stage) {
            best_stage = stage;
            best = node.nodeId;
        }
    }

    return best;
}

const UnlockedTalentNodes = struct {
    attrs: std.ArrayList([]const u8) = .empty,
    passive_skills: std.ArrayList([]const u8) = .empty,
    factory_skills: std.ArrayList([]const u8) = .empty,
};

fn unlockedTalentNodes(
    arena: std.mem.Allocator,
    growth: Assets.Tables.CharGrowthData,
    talent_nodes: Player.CharBag.Char.Talents,
) !UnlockedTalentNodes {
    var nodes: UnlockedTalentNodes = .{};

    for (growth.talentNodeMap) |pair| {
        const node = pair.Value;
        switch (node.nodeType) {
            .attr => if (node.attributeNodeInfo.breakStage <= talent_nodes.attr)
                try nodes.attrs.append(arena, node.nodeId),
            .passive_skill => if (node.passiveSkillNodeInfo.breakStage <= talent_nodes.passive_skill)
                try nodes.passive_skills.append(arena, node.nodeId),
            .factory_skill => if (node.factorySkillNodeInfo.breakStage <= talent_nodes.factory_skill)
                try nodes.factory_skills.append(arena, node.nodeId),
            else => {},
        }
    }

    return nodes;
}
