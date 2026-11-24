pub const MissionState = enum(u32) {
    none = 0,
    available = 1,
    processing = 2,
    completed = 3,
    failed = 4,
    disabled = 5,
};
