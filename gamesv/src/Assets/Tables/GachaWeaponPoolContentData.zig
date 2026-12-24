pub const file = "GachaWeaponPoolContentTable.json";

pub const Entry = struct {
    itemId: []const u8,
    isHardGuaranteeItem: bool = false,
    starLevel: i32 = 0,
    randomWeight: i32 = 1,
};

list: []const Entry = &.{},
