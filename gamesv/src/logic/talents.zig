// Beyond.GEnums.SkillGroupType
pub const SkillGroupType = enum(u32) {
    normal_attack = 0,
    normal_skill = 1,
    ultimate_skill = 2,
    combo_skill = 3,
};

// Beyond.GEnums.TalentNodeType
pub const TalentNodeType = enum(u32) {
    none = 0,
    char_break = 1,
    equip_break = 2,
    attr = 3,
    passive_skill = 4,
    factory_skill = 5,
};
