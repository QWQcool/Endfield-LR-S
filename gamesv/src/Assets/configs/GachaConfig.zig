const GachaConfig = @This();
const std = @import("std");
const Tables = @import("../Tables.zig");

pub const file = "GachaConfig.json";

pub const RatesConfig = struct {
    rate_denominator: u32 = 10000,
    star6_base_rate: u32 = 80,
    star5_base_rate: u32 = 800,
    featured_star6_win_numerator: u32 = 1,
    featured_star6_win_denominator: u32 = 2,
    featured_star5_win_numerator: u32 = 1,
    featured_star5_win_denominator: u32 = 2,
    star6_hard_pity: i32 = 80,
    star6_soft_pity_start: i32 = 65,
    star6_soft_pity_step: u32 = 500,
    star5_hard_pity: i32 = 10,
    featured_hard_guarantee: i32 = 120,
};

pub const PoolConfig = struct {
    id: []const u8 = "",
    gacha_type: i32 = 0, // 0 = char, 1 = weapon
    pool_type: i32 = 0,
    version: i32 = 0,
    sort_id: i32 = 0,
    cost_item_id: []const u8 = "",
    single_cost: i32 = 1,
    ten_cost: i32 = 10,
    featured_ids: []const []const u8 = &.{},
    rate_up_5star_ids: []const []const u8 = &.{},
    star6_candidates: []const []const u8 = &.{},
    star5_candidates: []const []const u8 = &.{},
    star4_candidates: []const []const u8 = &.{},
    star3_candidates: []const []const u8 = &.{},
};

enabled: bool = true,
unlock_all_chars: bool = true,
starter_char_ids: []const []const u8 = &.{},
char_rates: RatesConfig = .{},
weapon_rates: RatesConfig = .{
    .rate_denominator = 10000,
    .star6_base_rate = 400,
    .star5_base_rate = 1500,
    .featured_star6_win_numerator = 1,
    .featured_star6_win_denominator = 4,
    .featured_star5_win_numerator = 1,
    .featured_star5_win_denominator = 2,
    .star6_hard_pity = 40,
    .star6_soft_pity_start = 40,
    .star6_soft_pity_step = 0,
    .star5_hard_pity = 10,
    .featured_hard_guarantee = 80,
},
pools: []PoolConfig = &.{},

pub fn findPool(self: *const GachaConfig, pool_id: []const u8) ?*const PoolConfig {
    for (self.pools) |*pool| {
        if (std.mem.eql(u8, pool.id, pool_id)) return pool;
    }
    return null;
}

pub fn ratesFor(self: *const GachaConfig, gacha_type: i32) *const RatesConfig {
    return if (gacha_type == 0) &self.char_rates else &self.weapon_rates;
}

fn containsStr(slice: []const []const u8, needle: []const u8) bool {
    for (slice) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

pub fn populateFromTables(
    self: *GachaConfig,
    arena: std.mem.Allocator,
    tables: *const Tables,
    has_skill_map: *const std.StringArrayHashMapUnmanaged(void),
) !void {
    var char_star6: std.ArrayList([]const u8) = .empty;
    var char_star5: std.ArrayList([]const u8) = .empty;
    var char_star4: std.ArrayList([]const u8) = .empty;

    const char_dict = tables.str_to_num.getPtr("char_id");
    for (tables.character.keys(), tables.character.values()) |id, char_data| {
        if (char_dict) |dict| {
            if (!dict.dic.map.contains(id)) continue;
        }
        if (!has_skill_map.contains(id)) continue;
        switch (char_data.rarity) {
            6 => try char_star6.append(arena, id),
            5 => try char_star5.append(arena, id),
            else => try char_star4.append(arena, id),
        }
    }

    var wpn_star6: std.ArrayList([]const u8) = .empty;
    var wpn_star5: std.ArrayList([]const u8) = .empty;
    var wpn_star4: std.ArrayList([]const u8) = .empty;
    var wpn_star3: std.ArrayList([]const u8) = .empty;

    const item_dict = tables.str_to_num.getPtr("item_id");
    for (tables.weapon_basic.keys(), tables.weapon_basic.values()) |id, wpn_data| {
        if (item_dict) |dict| {
            if (!dict.dic.map.contains(id)) continue;
        }
        switch (wpn_data.rarity) {
            6 => try wpn_star6.append(arena, id),
            5 => try wpn_star5.append(arena, id),
            4 => try wpn_star4.append(arena, id),
            else => try wpn_star3.append(arena, id),
        }
    }

    if (self.pools.len == 0) {
        var all_pools: std.ArrayList(PoolConfig) = .empty;

        // Character pools (gacha_type = 0)
        for (tables.gacha_char_pool.values()) |pool| {
            var featured: std.ArrayList([]const u8) = .empty;
            var s6: std.ArrayList([]const u8) = .empty;
            var s5: std.ArrayList([]const u8) = .empty;
            var s4: std.ArrayList([]const u8) = .empty;

            for (pool.upCharIds) |cid| {
                if (!containsStr(featured.items, cid)) {
                    try featured.append(arena, cid);
                }
            }

            if (tables.gacha_char_pool_content.getPtr(pool.id)) |content| {
                for (content.list) |entry| {
                    if (entry.isHardGuaranteeItem and !containsStr(featured.items, entry.charId)) {
                        try featured.append(arena, entry.charId);
                    }
                    switch (entry.starLevel) {
                        6 => try s6.append(arena, entry.charId),
                        5 => try s5.append(arena, entry.charId),
                        else => try s4.append(arena, entry.charId),
                    }
                }
            }

            if (s6.items.len == 0) try s6.appendSlice(arena, char_star6.items);
            if (s5.items.len == 0) try s5.appendSlice(arena, char_star5.items);
            if (s4.items.len == 0) try s4.appendSlice(arena, char_star4.items);

            const cost_id: []const u8 = if (pool.ticketGachaSingleLt.len > 0)
                pool.ticketGachaSingleLt
            else if (pool.type == 2)
                "item_ticketgacha_standard_single"
            else if (pool.type == 1)
                "item_ticketgacha_beginner_ten"
            else
                "item_ticketgacha_special_single";

            try all_pools.append(arena, .{
                .id = pool.id,
                .gacha_type = 0,
                .pool_type = pool.type,
                .version = pool.gachaPoolVersion,
                .sort_id = pool.sortId,
                .cost_item_id = cost_id,
                .single_cost = 1,
                .ten_cost = 10,
                .featured_ids = try featured.toOwnedSlice(arena),
                .star6_candidates = try s6.toOwnedSlice(arena),
                .star5_candidates = try s5.toOwnedSlice(arena),
                .star4_candidates = try s4.toOwnedSlice(arena),
            });
        }

        // Weapon pools (gacha_type = 1)
        for (tables.gacha_weapon_pool.values()) |pool| {
            var featured: std.ArrayList([]const u8) = .empty;
            var s6: std.ArrayList([]const u8) = .empty;
            var s5: std.ArrayList([]const u8) = .empty;
            var s4: std.ArrayList([]const u8) = .empty;
            var s3: std.ArrayList([]const u8) = .empty;

            for (pool.upWeaponIds) |wid| {
                if (!containsStr(featured.items, wid)) {
                    try featured.append(arena, wid);
                }
            }

            if (tables.gacha_weapon_pool_content.getPtr(pool.id)) |content| {
                for (content.list) |entry| {
                    if (entry.isHardGuaranteeItem and !containsStr(featured.items, entry.itemId)) {
                        try featured.append(arena, entry.itemId);
                    }
                    switch (entry.starLevel) {
                        6 => try s6.append(arena, entry.itemId),
                        5 => try s5.append(arena, entry.itemId),
                        4 => try s4.append(arena, entry.itemId),
                        else => try s3.append(arena, entry.itemId),
                    }
                }
            }

            if (s6.items.len == 0) try s6.appendSlice(arena, wpn_star6.items);
            if (s5.items.len == 0) try s5.appendSlice(arena, wpn_star5.items);
            if (s4.items.len == 0) try s4.appendSlice(arena, wpn_star4.items);
            if (s3.items.len == 0) try s3.appendSlice(arena, wpn_star3.items);

            const cost_id: []const u8 = if (pool.ticketGachaTenLt.len > 0)
                pool.ticketGachaTenLt
            else
                "item_gachabyproducts_weapongold";

            try all_pools.append(arena, .{
                .id = pool.id,
                .gacha_type = 1,
                .pool_type = pool.type,
                .version = pool.gachaPoolVersion,
                .sort_id = pool.sortId,
                .cost_item_id = cost_id,
                .single_cost = 1,
                .ten_cost = 10,
                .featured_ids = try featured.toOwnedSlice(arena),
                .star6_candidates = try s6.toOwnedSlice(arena),
                .star5_candidates = try s5.toOwnedSlice(arena),
                .star4_candidates = try s4.toOwnedSlice(arena),
                .star3_candidates = try s3.toOwnedSlice(arena),
            });
        }

        std.mem.sort(PoolConfig, all_pools.items, {}, struct {
            fn lessThan(_: void, a: PoolConfig, b: PoolConfig) bool {
                if (a.gacha_type != b.gacha_type) return a.gacha_type < b.gacha_type;
                if (a.gacha_type == 0) {
                    return a.sort_id < b.sort_id;
                }
                return a.sort_id > b.sort_id;
            }
        }.lessThan);

        self.pools = try all_pools.toOwnedSlice(arena);
    } else {
        for (self.pools) |*pool| {
            if (pool.gacha_type == 0) {
                if (pool.star6_candidates.len == 0) pool.star6_candidates = char_star6.items;
                if (pool.star5_candidates.len == 0) pool.star5_candidates = char_star5.items;
                if (pool.star4_candidates.len == 0) pool.star4_candidates = char_star4.items;
            } else {
                if (pool.star6_candidates.len == 0) pool.star6_candidates = wpn_star6.items;
                if (pool.star5_candidates.len == 0) pool.star5_candidates = wpn_star5.items;
                if (pool.star4_candidates.len == 0) pool.star4_candidates = wpn_star4.items;
                if (pool.star3_candidates.len == 0) pool.star3_candidates = wpn_star3.items;
            }
        }
    }
}
