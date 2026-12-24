pub const file = "GachaCharPoolContentTable.json";

pub const Entry = struct {
    charId: []const u8,
    isHardGuaranteeItem: bool = false,
    starLevel: i32 = 0,
};

list: []const Entry = &.{},
