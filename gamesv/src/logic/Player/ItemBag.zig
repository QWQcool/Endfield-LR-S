const ItemBag = @This();
const std = @import("std");
const common = @import("common");

const Allocator = std.mem.Allocator;

weapon_depot: std.MultiArrayList(Weapon),

pub fn deinit(bag: *ItemBag, gpa: Allocator) void {
    bag.weapon_depot.deinit(gpa);
}

pub fn addWeapon(bag: *ItemBag, gpa: Allocator, weapon: Weapon) Allocator.Error!WeaponIndex {
    try bag.weapon_depot.append(gpa, weapon);
    return @fromBackingInt(@as(u64, @intCast(bag.weapon_depot.len - 1)));
}

pub const WeaponIndex = enum(u64) {
    _,

    pub fn instId(i: WeaponIndex) u64 {
        return @backingInt(i) + 1;
    }
};

pub const Weapon = struct {
    template_id: i32,
    exp: u32,
    weapon_lv: u32,
    refine_lv: u32,
    breakthrough_lv: u32,
    attach_gem_id: u64,
};
