const Gacha = @This();
const std = @import("std");

const Allocator = std.mem.Allocator;

pub const max_pools = 96;
pub const max_categories = 16;
pub const max_pool_id_len = 64;

pub const PoolRecord = extern struct {
    pool_id: [max_pool_id_len]u8 = @splat(0),
    pool_id_len: u8 = 0,
    total_pull_count: i32 = 0,
    hard_guarantee_progress: i32 = 0,
    soft_guarantee_progress: i32 = 0,
    star5_soft_guarantee_progress: i32 = 0,
    up_got_count: i32 = 0,
    star6_got_count: i32 = 0,
    version: i32 = 0,
    version_confirmed: bool = false,
    guaranteed_up_star6: bool = false,
    guaranteed_up_star5: bool = false,

    pub fn id(self: *const PoolRecord) []const u8 {
        return self.pool_id[0..self.pool_id_len];
    }

    pub fn setId(self: *PoolRecord, value: []const u8) void {
        const len = @min(value.len, max_pool_id_len);
        @memset(&self.pool_id, 0);
        @memcpy(self.pool_id[0..len], value[0..len]);
        self.pool_id_len = @intCast(len);
    }
};

pub const CategoryRecord = extern struct {
    gacha_type: i32 = 0,
    gacha_pool_type: i32 = 0,
    total_pull_count: i32 = 0,
    soft_guarantee_progress: i32 = 0,
    star5_soft_guarantee_progress: i32 = 0,
    star6_got_count: i32 = 0,
};

pub const Data = extern struct {
    pool_count: u32 = 0,
    pools: [max_pools]PoolRecord = @splat(.{}),
    category_count: u32 = 0,
    categories: [max_categories]CategoryRecord = @splat(.{}),
};

data: Data = .{},

pub fn getPoolRecord(self: *const Gacha, pool_id: []const u8) ?*const PoolRecord {
    const count = @min(self.data.pool_count, max_pools);
    for (self.data.pools[0..count]) |*rec| {
        if (std.mem.eql(u8, rec.id(), pool_id)) return rec;
    }
    return null;
}

pub fn getOrAddPoolRecord(self: *Gacha, pool_id: []const u8) *PoolRecord {
    const count = @min(self.data.pool_count, max_pools);
    for (self.data.pools[0..count]) |*rec| {
        if (std.mem.eql(u8, rec.id(), pool_id)) return rec;
    }
    if (count < max_pools) {
        const rec = &self.data.pools[count];
        rec.* = .{};
        rec.setId(pool_id);
        self.data.pool_count = count + 1;
        return rec;
    }
    return &self.data.pools[0];
}

pub fn getCategoryRecord(self: *const Gacha, gacha_type: i32, cat_type: i32) ?*const CategoryRecord {
    const count = @min(self.data.category_count, max_categories);
    for (self.data.categories[0..count]) |*rec| {
        if (rec.gacha_type == gacha_type and rec.gacha_pool_type == cat_type) return rec;
    }
    return null;
}

pub fn getOrAddCategoryRecord(self: *Gacha, gacha_type: i32, cat_type: i32) *CategoryRecord {
    const count = @min(self.data.category_count, max_categories);
    for (self.data.categories[0..count]) |*rec| {
        if (rec.gacha_type == gacha_type and rec.gacha_pool_type == cat_type) return rec;
    }
    if (count < max_categories) {
        const rec = &self.data.categories[count];
        rec.* = .{ .gacha_type = gacha_type, .gacha_pool_type = cat_type };
        self.data.category_count = count + 1;
        return rec;
    }
    return &self.data.categories[0];
}

pub fn deinit(_: *Gacha, _: Allocator) void {}
