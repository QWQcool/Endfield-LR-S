const std = @import("std");
const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Assets = @import("../../Assets.zig");
const Session = @import("../../Session.zig");
const fs = @import("../../fs.zig");
const configs = @import("../../Assets/configs.zig");

const messaging = logic.messaging;
const Player = logic.Player;
const Io = std.Io;

fn isFeatured(pool: *const configs.GachaConfig.PoolConfig, id: []const u8) bool {
    for (pool.featured_ids) |f_id| {
        if (std.mem.eql(u8, f_id, id)) return true;
    }
    return false;
}

fn weaponExistsInDepot(bag: *const Player.ItemBag, template_id: i32) bool {
    for (bag.weapon_depot.items(.template_id)) |tid| {
        if (tid == template_id) return true;
    }
    return false;
}

fn rollRarity(
    rand: std.Random,
    rec: *Player.Gacha.PoolRecord,
    rates: *const configs.GachaConfig.RatesConfig,
    pool: *const configs.GachaConfig.PoolConfig,
) i32 {
    const hard_pull_num = rec.hard_guarantee_progress + 1;
    if (rates.featured_hard_guarantee > 0 and
        pool.featured_ids.len > 0 and
        rec.up_got_count == 0 and
        hard_pull_num >= rates.featured_hard_guarantee)
    {
        return 6;
    }

    const pull_num = rec.soft_guarantee_progress + 1;
    if (pull_num >= rates.star6_hard_pity) return 6;

    const denom = if (rates.rate_denominator > 0) rates.rate_denominator else 10000;
    var star6_rate: u32 = rates.star6_base_rate;
    if (pull_num >= rates.star6_soft_pity_start and rates.star6_soft_pity_step > 0) {
        const extra_pulls: u32 = @intCast(pull_num - rates.star6_soft_pity_start + 1);
        star6_rate = @min(denom, star6_rate +| (extra_pulls *| rates.star6_soft_pity_step));
    }

    const roll = rand.intRangeLessThan(u32, 0, denom);
    if (roll < star6_rate) return 6;

    if (rec.star5_soft_guarantee_progress + 1 >= rates.star5_hard_pity) return 5;
    if (roll < star6_rate +| rates.star5_base_rate) return 5;

    return 4;
}

fn chooseItem(
    rand: std.Random,
    rec: *Player.Gacha.PoolRecord,
    rates: *const configs.GachaConfig.RatesConfig,
    pool: *const configs.GachaConfig.PoolConfig,
    rarity: i32,
) []const u8 {
    if (rarity == 6) {
        if (pool.featured_ids.len > 0) {
            const hard_pull_num = rec.hard_guarantee_progress + 1;
            const force_featured = (rates.featured_hard_guarantee > 0 and
                rec.up_got_count == 0 and
                hard_pull_num >= rates.featured_hard_guarantee);
            const win_num = rates.featured_star6_win_numerator;
            const win_den = if (rates.featured_star6_win_denominator > 0) rates.featured_star6_win_denominator else 2;
            const win_featured = force_featured or rec.guaranteed_up_star6 or (rand.intRangeLessThan(u32, 0, win_den) < win_num);
            if (win_featured) {
                rec.guaranteed_up_star6 = false;
                const idx = rand.intRangeLessThan(usize, 0, pool.featured_ids.len);
                return pool.featured_ids[idx];
            }
            var non_featured_count: usize = 0;
            for (pool.star6_candidates) |cid| {
                if (!isFeatured(pool, cid)) non_featured_count += 1;
            }
            if (non_featured_count > 0) {
                const target = rand.intRangeLessThan(usize, 0, non_featured_count);
                var seen: usize = 0;
                for (pool.star6_candidates) |cid| {
                    if (!isFeatured(pool, cid)) {
                        if (seen == target) {
                            rec.guaranteed_up_star6 = true;
                            return cid;
                        }
                        seen += 1;
                    }
                }
            }
            if (pool.star6_candidates.len > 0) {
                const idx = rand.intRangeLessThan(usize, 0, pool.star6_candidates.len);
                const chosen = pool.star6_candidates[idx];
                rec.guaranteed_up_star6 = !isFeatured(pool, chosen);
                return chosen;
            }
            rec.guaranteed_up_star6 = true;
        }
        if (pool.star6_candidates.len > 0) {
            const idx = rand.intRangeLessThan(usize, 0, pool.star6_candidates.len);
            return pool.star6_candidates[idx];
        }
    } else if (rarity == 5) {
        if (pool.rate_up_5star_ids.len > 0) {
            const win_num = rates.featured_star5_win_numerator;
            const win_den = if (rates.featured_star5_win_denominator > 0) rates.featured_star5_win_denominator else 2;
            const win_featured = rec.guaranteed_up_star5 or (rand.intRangeLessThan(u32, 0, win_den) < win_num);
            if (win_featured) {
                rec.guaranteed_up_star5 = false;
                const idx = rand.intRangeLessThan(usize, 0, pool.rate_up_5star_ids.len);
                return pool.rate_up_5star_ids[idx];
            }
            rec.guaranteed_up_star5 = true;
        }
        if (pool.star5_candidates.len > 0) {
            const idx = rand.intRangeLessThan(usize, 0, pool.star5_candidates.len);
            return pool.star5_candidates[idx];
        }
    } else {
        if (pool.star4_candidates.len > 0) {
            const idx = rand.intRangeLessThan(usize, 0, pool.star4_candidates.len);
            return pool.star4_candidates[idx];
        }
        if (pool.star3_candidates.len > 0) {
            const idx = rand.intRangeLessThan(usize, 0, pool.star3_candidates.len);
            return pool.star3_candidates[idx];
        }
    }

    if (pool.star6_candidates.len > 0) return pool.star6_candidates[0];
    return if (pool.gacha_type == 0) "chr_0026_lastrite" else "wpn_sword_0007";
}

fn sendPoolRoleDataUpdate(
    session: *Session,
    pool: *const configs.GachaConfig.PoolConfig,
    rec: *const Player.Gacha.PoolRecord,
    cat: *const Player.Gacha.CategoryRecord,
) !void {
    try session.send(pb.SC_GACHA_MODIFY_POOL_ROLE_DATA{
        .gacha_type = pool.gacha_type,
        .gacha_pool_id = pool.id,
        .gacha_pool_role_data = .{
            .gacha_pool_id = pool.id,
            .is_closed = false,
            .personal_close_reason = 0,
            .total_pull_count = rec.total_pull_count,
            .hard_guarantee_progress = rec.hard_guarantee_progress,
            .soft_guarantee_progress = rec.soft_guarantee_progress,
            .star5_soft_guarantee_progress = rec.star5_soft_guarantee_progress,
            .up_got_count = rec.up_got_count,
            .timestamp_to_close = 0,
            .free_ten_pull_count = 0,
            .choice_pack_count = 0,
            .star6_got_count = rec.star6_got_count,
            .gacha_pool_version = rec.version,
            .gacha_pool_version_confirmed = rec.version_confirmed,
        },
        .gacha_pool_category_role_data = .{
            .gacha_pool_type = cat.gacha_pool_type,
            .total_pull_count = cat.total_pull_count,
            .soft_guarantee_progress = cat.soft_guarantee_progress,
            .star5_soft_guarantee_progress = cat.star5_soft_guarantee_progress,
            .star6_got_count = cat.star6_got_count,
        },
    });
}

fn executePulls(
    pull_times: usize,
    pool_id: []const u8,
    gacha_type: i32,
    session: *Session,
    assets: *const Assets,
    gacha: Player.Component(.gacha),
    char_bag: Player.Component(.char_bag),
    item_bag: Player.Component(.item_bag),
    player_id: logic.World.PlayerId,
    io: Io,
    gpa: logic.Resource.Allocator(.gpa),
    arena: logic.Resource.Allocator(.arena),
) !void {
    const pool = assets.gacha_config.findPool(pool_id) orelse blk: {
        for (assets.gacha_config.pools) |*p| {
            if (p.gacha_type == gacha_type) break :blk p;
        }
        if (assets.gacha_config.pools.len > 0) break :blk &assets.gacha_config.pools[0];
        return;
    };

    const rates = assets.gacha_config.ratesFor(pool.gacha_type);
    const rec = gacha.data.getOrAddPoolRecord(pool.id);
    const cat = gacha.data.getOrAddCategoryRecord(pool.gacha_type, pool.pool_type);

    var pull_up_count: i32 = 0;
    var pull_star6_count: i32 = 0;
    var pull_star5_count: i32 = 0;
    var chars_dirty = false;
    var weapons_dirty = false;

    var ori_ids: std.ArrayList([]const u8) = .empty;
    var final_results: std.ArrayList(pb.SCD_GACHA_FINAL_RESULT) = .empty;

    var prng: std.Random.DefaultPrng = .init(@truncate(@as(u96, @bitCast(Io.Clock.real.now(io).nanoseconds))));
    const rand = prng.random();
    const current_timestamp: i64 = @intCast(Io.Clock.real.now(io).toSeconds());

    for (0..pull_times) |_| {
        const rarity = rollRarity(rand, rec, rates, pool);
        const item_id = chooseItem(rand, rec, rates, pool, rarity);

        const is_up_item = (rarity == 6 and isFeatured(pool, item_id));
        if (is_up_item) pull_up_count += 1;
        if (rarity == 6) pull_star6_count += 1;
        if (rarity == 5) pull_star5_count += 1;

        rec.total_pull_count += 1;
        cat.total_pull_count += 1;

        if (rarity == 6) {
            rec.soft_guarantee_progress = 0;
            rec.star6_got_count += 1;
            cat.soft_guarantee_progress = 0;
            cat.star6_got_count += 1;
            if (is_up_item) {
                rec.up_got_count += 1;
                rec.hard_guarantee_progress = 0;
            } else {
                rec.hard_guarantee_progress += 1;
            }
            rec.star5_soft_guarantee_progress = 0;
            cat.star5_soft_guarantee_progress = 0;
        } else if (rarity == 5) {
            rec.soft_guarantee_progress += 1;
            rec.hard_guarantee_progress += 1;
            rec.star5_soft_guarantee_progress = 0;
            cat.soft_guarantee_progress += 1;
            cat.star5_soft_guarantee_progress = 0;
        } else {
            rec.soft_guarantee_progress += 1;
            rec.hard_guarantee_progress += 1;
            rec.star5_soft_guarantee_progress += 1;
            cat.soft_guarantee_progress += 1;
            cat.star5_soft_guarantee_progress += 1;
        }

        var is_new = false;

        if (pool.gacha_type == 0) {
            const char_id_num = assets.strToNum(.char_id, item_id) orelse 0;
            const already_owned = char_id_num != 0 and char_bag.data.charIndexById(char_id_num) != null;

            if (!already_owned and char_id_num != 0) {
                is_new = true;
                chars_dirty = true;

                const weapon_template_id: i32 = blk: {
                    if (assets.table(.char_wpn_recommend).getPtr(item_id)) |recommend| {
                        if (recommend.weaponIds1.len > 0) {
                            if (assets.strToNum(.item_id, recommend.weaponIds1[0])) |num|
                                break :blk num;
                        }
                    }
                    if (assets.table(.character).getPtr(item_id)) |char_data| {
                        for (assets.table(.weapon_basic).values()) |weapon| {
                            if (weapon.weaponType == char_data.weaponType) {
                                if (assets.strToNum(.item_id, weapon.weaponId)) |num|
                                    break :blk num;
                            }
                        }
                    }
                    break :blk 0;
                };

                const weapon_index = try item_bag.data.addWeapon(gpa.interface, .{
                    .template_id = weapon_template_id,
                    .exp = 0,
                    .weapon_lv = 1,
                    .refine_lv = 0,
                    .breakthrough_lv = 0,
                    .attach_gem_id = 0,
                });
                weapons_dirty = true;

                const hp, const sp = blk: {
                    if (assets.table(.character).getPtr(item_id)) |char_data| {
                        if (char_data.attributes.len > 0) {
                            var h: f64 = 100.0;
                            var s: f32 = 100.0;
                            for (char_data.attributes[0].Attribute.attrs) |attr| {
                                if (attr.attrType == .max_hp) h = attr.attrValue;
                                if (attr.attrType == .max_ultimate_sp) s = @floatCast(attr.attrValue);
                            }
                            break :blk .{ h, s };
                        }
                    }
                    break :blk .{ 100.0, 100.0 };
                };

                const new_char_index = try char_bag.data.addChar(gpa.interface, .{
                    .template_id = char_id_num,
                    .level = 1,
                    .exp = 0,
                    .is_dead = false,
                    .hp = hp,
                    .ultimate_sp = sp,
                    .weapon_id = weapon_index,
                    .own_time = current_timestamp,
                    .equip_medicine_id = 0,
                    .potential_level = 0,
                    .talent_nodes = .{
                        .char_break = 0,
                        .attr = 0,
                        .passive_skill = 0,
                        .factory_skill = 0,
                    },
                });

                var depot_mod: pb.SCD_ITEM_DEPOT_MODIFY = .{};
                try depot_mod.inst_list.append(arena.interface, .{
                    .count = 1,
                    .inst = .{
                        .inst_id = weapon_index.instId(),
                        .inst_impl = .{ .weapon = .{
                            .inst_id = weapon_index.instId(),
                            .template_id = weapon_template_id,
                            .exp = 0,
                            .weapon_lv = 1,
                            .refine_lv = 0,
                            .breakthrough_lv = 0,
                            .attach_gem_id = 0,
                            .equip_char_id = new_char_index.objectId(),
                        } },
                    },
                });
                var scope_mod: pb.SC_ITEM_BAG_SCOPE_MODIFY = .{ .scope_name = 1 };
                try scope_mod.depot.append(arena.interface, .{ .key = 1, .value = depot_mod });
                try session.send(scope_mod);

                var char_info: pb.CHAR_INFO = .{
                    .objid = new_char_index.objectId(),
                    .templateid = item_id,
                    .char_type = .DefaultType,
                    .level = 1,
                    .exp = 0,
                    .is_dead = false,
                    .weapon_id = weapon_index.instId(),
                    .own_time = current_timestamp,
                    .equip_medicine_id = 0,
                    .potential_level = 0,
                    .battle_info = .{ .hp = hp, .ultimatesp = sp },
                    .battle_mgr_info = .{
                        .msg_generation = @truncate(new_char_index.objectId()),
                        .battle_inst_id = @truncate(new_char_index.objectId()),
                        .part_inst_info = .{},
                    },
                    .trial_data = .{},
                };

                if (assets.char_skill_map.map.getPtr(item_id)) |skills| {
                    char_info.normal_skill = skills.normal_skill;
                    char_info.skill_info = .{
                        .normal_skill = skills.normal_skill,
                        .combo_skill = skills.combo_skill,
                        .ultimate_skill = skills.ultimate_skill,
                        .disp_normal_attack_skill = skills.attack_skill,
                    };
                    try char_info.skill_info.?.level_info.ensureTotalCapacity(arena.interface, skills.all_skills.len);
                    for (skills.all_skills) |sname| {
                        char_info.skill_info.?.level_info.appendAssumeCapacity(.{
                            .skill_id = sname,
                            .skill_max_level = 3,
                            .skill_level = 1,
                        });
                    }
                }

                try session.send(pb.SC_CHAR_BAG_ADD_CHAR{
                    .char = char_info,
                    .scope_name = 1,
                });
            } else if (char_id_num != 0) {
                if (char_bag.data.charIndexById(char_id_num)) |idx| {
                    const pot = &char_bag.data.chars.items(.potential_level)[@backingInt(idx)];
                    if (pot.* < 5) {
                        pot.* += 1;
                        chars_dirty = true;
                    }
                }
            }
        } else {
            const weapon_tmpl_id = assets.strToNum(.item_id, item_id) orelse 0;
            if (weapon_tmpl_id != 0) {
                is_new = !weaponExistsInDepot(item_bag.data, weapon_tmpl_id);
                const weapon_index = try item_bag.data.addWeapon(gpa.interface, .{
                    .template_id = weapon_tmpl_id,
                    .exp = 0,
                    .weapon_lv = 1,
                    .refine_lv = 0,
                    .breakthrough_lv = 0,
                    .attach_gem_id = 0,
                });
                weapons_dirty = true;

                var depot_mod: pb.SCD_ITEM_DEPOT_MODIFY = .{};
                try depot_mod.inst_list.append(arena.interface, .{
                    .count = 1,
                    .inst = .{
                        .inst_id = weapon_index.instId(),
                        .inst_impl = .{ .weapon = .{
                            .inst_id = weapon_index.instId(),
                            .template_id = weapon_tmpl_id,
                            .exp = 0,
                            .weapon_lv = 1,
                            .refine_lv = 0,
                            .breakthrough_lv = 0,
                            .attach_gem_id = 0,
                            .equip_char_id = 0,
                        } },
                    },
                });
                var scope_mod: pb.SC_ITEM_BAG_SCOPE_MODIFY = .{ .scope_name = 1 };
                try scope_mod.depot.append(arena.interface, .{ .key = 1, .value = depot_mod });
                try session.send(scope_mod);
            }
        }

        try ori_ids.append(arena.interface, item_id);
        try final_results.append(arena.interface, .{
            .item_id = item_id,
            .reward_item_id = "",
            .reward_ids = .empty,
            .is_new = is_new,
            .first_got_reward_id = "",
        });
    }

    try session.send(pb.SC_GACHA_SYNC_PULL_RESULT{
        .gacha_type = pool.gacha_type,
        .gacha_pool_id = pool.id,
        .ori_result_ids = ori_ids,
        .final_results = final_results,
        .up_got_count = pull_up_count,
        .star6_got_count = pull_star6_count,
        .star5_got_count = pull_star5_count,
    });

    try sendPoolRoleDataUpdate(session, pool, rec, cat);

    const data_dir = fs.persistence.openPlayerDataDir(io, player_id.uid.view()) catch return;
    defer data_dir.close(io);
    fs.persistence.saveGachaComponent(io, data_dir, gacha.data) catch {};
    if (chars_dirty) {
        fs.persistence.saveCharBagComponent(io, data_dir, char_bag.data, .chars) catch {};
    }
    if (weapons_dirty) {
        fs.persistence.saveItemBagComponent(io, data_dir, item_bag.data) catch {};
    }
}

pub fn onCsGachaSinglePullReq(
    request: messaging.Request(pb.CS_GACHA_SINGLE_PULL_REQ),
    assets: *const Assets,
    gacha: Player.Component(.gacha),
    char_bag: Player.Component(.char_bag),
    item_bag: Player.Component(.item_bag),
    player_id: logic.World.PlayerId,
    io: Io,
    gpa: logic.Resource.Allocator(.gpa),
    arena: logic.Resource.Allocator(.arena),
) !void {
    try executePulls(
        1,
        request.message.gacha_pool_id,
        request.message.gacha_type,
        request.session,
        assets,
        gacha,
        char_bag,
        item_bag,
        player_id,
        io,
        gpa,
        arena,
    );
}

pub fn onCsGachaTenPullReq(
    request: messaging.Request(pb.CS_GACHA_TEN_PULL_REQ),
    assets: *const Assets,
    gacha: Player.Component(.gacha),
    char_bag: Player.Component(.char_bag),
    item_bag: Player.Component(.item_bag),
    player_id: logic.World.PlayerId,
    io: Io,
    gpa: logic.Resource.Allocator(.gpa),
    arena: logic.Resource.Allocator(.arena),
) !void {
    try executePulls(
        10,
        request.message.gacha_pool_id,
        request.message.gacha_type,
        request.session,
        assets,
        gacha,
        char_bag,
        item_bag,
        player_id,
        io,
        gpa,
        arena,
    );
}

pub fn onCsGachaConfirmGachaPoolVersionReq(
    request: messaging.Request(pb.CS_GACHA_CONFIRM_GACHA_POOL_VERSION_REQ),
    assets: *const Assets,
    gacha: Player.Component(.gacha),
    player_id: logic.World.PlayerId,
    io: Io,
) !void {
    const pool = assets.gacha_config.findPool(request.message.gacha_pool_id) orelse return;
    const rec = gacha.data.getOrAddPoolRecord(pool.id);
    const cat = gacha.data.getOrAddCategoryRecord(pool.gacha_type, pool.pool_type);
    rec.version = pool.version;
    rec.version_confirmed = true;

    try sendPoolRoleDataUpdate(request.session, pool, rec, cat);

    const data_dir = fs.persistence.openPlayerDataDir(io, player_id.uid.view()) catch return;
    defer data_dir.close(io);
    fs.persistence.saveGachaComponent(io, data_dir, gacha.data) catch {};
}

pub fn onCsGachaConfirmRewardReq(
    request: messaging.Request(pb.CS_GACHA_CONFIRM_REWARD_REQ),
) !void {
    _ = request;
}

pub fn onCsGachaClaimCumulativeRewardReq(
    request: messaging.Request(pb.CS_GACHA_CLAIM_CUMULATIVE_REWARD_REQ),
) !void {
    _ = request;
}

pub fn onCsGachaSelectChoicePackReq(
    request: messaging.Request(pb.CS_GACHA_SELECT_CHOICE_PACK_REQ),
) !void {
    _ = request;
}
