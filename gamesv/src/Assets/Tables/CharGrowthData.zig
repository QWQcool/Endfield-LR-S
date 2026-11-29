const logic = @import("../../logic.zig");

pub const file = "CharGrowthTable.json";

const SkillGroupData = struct {
    skillGroupType: logic.talents.SkillGroupType,
};

const SkillGroupPair = struct {
    Key: []const u8,
    Value: SkillGroupData,
};

skillGroupMap: []const SkillGroupPair,
