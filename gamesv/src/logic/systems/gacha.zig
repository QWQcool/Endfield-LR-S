const std = @import("std");
const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Assets = @import("../../Assets.zig");
const Session = @import("../../Session.zig");

const Player = logic.Player;

const core_currencies = [_]struct { id: []const u8, amount: i64 }{
    .{ .id = "item_diamond", .amount = 999_999 },
    .{ .id = "item_gold", .amount = 999_999 },
    .{ .id = "item_originium_recharge", .amount = 99_999 },
    .{ .id = "item_gachabyproducts_weapongold", .amount = 999_999 },
    .{ .id = "item_gachabyproducts_weaponticket", .amount = 99_999 },
    .{ .id = "item_gachabyproducts_charticket", .amount = 99_999 },
    .{ .id = "item_gachabyproducts_potentialticket", .amount = 99_999 },
};

pub fn syncWallet(
    _: logic.event.Receiver(.login),
    assets: *const Assets,
    session: *Session,
    arena: logic.Resource.Allocator(.arena),
) !void {
    var wallet: pb.SC_SYNC_WALLET = .{};

    for (core_currencies) |entry| {
        try wallet.money_list.append(arena.interface, .{
            .id = entry.id,
            .amount = entry.amount,
        });
    }

    for (assets.str_to_num_dicts.item_id.dic.map.keys()) |item_id| {
        if (std.mem.find(u8, item_id, "ticketgacha") != null or
            std.mem.find(u8, item_id, "ticketweaponbox") != null)
        {
            try wallet.money_list.append(arena.interface, .{
                .id = item_id,
                .amount = 9_999,
            });
        }
    }

    try session.send(wallet);
}

pub fn syncGacha(
    _: logic.event.Receiver(.login),
    assets: *const Assets,
    session: *Session,
    gacha: Player.Component(.gacha),
    arena: logic.Resource.Allocator(.arena),
) !void {
    if (!assets.gacha_config.enabled) return;

    var char_pool_mgr: pb.SCD_GACHA_POOL_MGR = .{};
    var weapon_pool_mgr: pb.SCD_GACHA_POOL_MGR = .{};

    for (assets.gacha_config.pools) |pool| {
        const mgr = if (pool.gacha_type == 0) &char_pool_mgr else &weapon_pool_mgr;

        try mgr.gacha_pool_infos.append(arena.interface, .{
            .gacha_pool_id = pool.id,
            .open_time = 0,
            .close_time = 4102444800,
            .is_closed = false,
            .public_close_reason = 0,
        });

        const rec = gacha.data.getOrAddPoolRecord(pool.id);
        rec.version = pool.version;
        rec.version_confirmed = true;

        try mgr.gacha_pool_role_datas.append(arena.interface, .{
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
        });

        const cat = gacha.data.getOrAddCategoryRecord(pool.gacha_type, pool.pool_type);
        var has_cat = false;
        for (mgr.gacha_pool_category_role_datas.items) |c| {
            if (c.gacha_pool_type == cat.gacha_pool_type) {
                has_cat = true;
                break;
            }
        }
        if (!has_cat) {
            try mgr.gacha_pool_category_role_datas.append(arena.interface, .{
                .gacha_pool_type = cat.gacha_pool_type,
                .total_pull_count = cat.total_pull_count,
                .soft_guarantee_progress = cat.soft_guarantee_progress,
                .star5_soft_guarantee_progress = cat.star5_soft_guarantee_progress,
                .star6_got_count = cat.star6_got_count,
            });
        }
    }

    try session.send(pb.SC_GACHA_SYNC{
        .char_gacha_pool = char_pool_mgr,
        .weapon_gacha_pool = weapon_pool_mgr,
    });
}
