m_id: []const u8,
m_idNum: i32,
m_scope: u8,
m_isSeamless: bool,
m_mapIdStr: []const u8,
m_isDimensionLevel: bool,
m_dimensionSourceLevelId: []const u8,
m_startPos: Vector,
m_playerInitPos: Vector,
m_playerInitRot: Vector,

pub const Vector = struct {
    x: f32,
    y: f32,
    z: f32,
};
