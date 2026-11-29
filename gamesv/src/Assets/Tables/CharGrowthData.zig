const logic = @import("../../logic.zig");

pub const file = "CharGrowthTable.json";

const SkillNodeInfo = struct {
    breakStage: u32,
};

const AttributeNodeInfo = struct {
    breakStage: u32,
};

pub const TalentNode = struct {
    factorySkillNodeInfo: SkillNodeInfo,
    passiveSkillNodeInfo: SkillNodeInfo,
    attributeNodeInfo: AttributeNodeInfo,
    nodeId: []const u8,
    nodeType: logic.talents.TalentNodeType,
};

pub const TalentNodePair = struct {
    Key: []const u8,
    Value: TalentNode,
};

const CharBreakCostData = struct {
    breakStage: u32,
    nodeId: []const u8,
    nodeType: logic.talents.TalentNodeType,
};

const CharBreakCostPair = struct {
    Key: []const u8,
    Value: CharBreakCostData,
};

const SkillGroupData = struct {
    skillGroupType: logic.talents.SkillGroupType,
};

const SkillGroupPair = struct {
    Key: []const u8,
    Value: SkillGroupData,
};

talentNodeMap: []const TalentNodePair,
charBreakCostMap: []const CharBreakCostPair,
skillGroupMap: []const SkillGroupPair,
