const std = @import("std");
const pb = @import("proto").pb;
const logic = @import("../../logic.zig");
const Assets = @import("../../Assets.zig");
const Session = @import("../../Session.zig");

const Player = logic.Player;

pub fn syncItemBagScopes(
    rx: logic.event.Receiver(.login),
    assets: *const Assets,
    session: *Session,
    item_bag: Player.Component(.item_bag),
    char_bag: Player.Component(.char_bag),
    arena: logic.Resource.Allocator(.arena),
) !void {
    _ = rx;

    var item_bag_scope_sync: pb.SC_ITEM_BAG_SCOPE_SYNC = .{
        .bag = .init,
        .quick_bar = .init,
        .assistant = .init,
        .scope_name = 1,
    };

    var weapon_depot: pb.SCD_ITEM_DEPOT = .init;
    try weapon_depot.inst_list.ensureTotalCapacity(arena.interface, item_bag.data.weapon_depot.len);

    const weapon_slice = item_bag.data.weapon_depot.slice();

    for (0..weapon_slice.len) |i| {
        const weapon_index: Player.ItemBag.WeaponIndex = @fromBackingInt(@intCast(i));
        const weapon = weapon_slice.get(i);

        weapon_depot.inst_list.appendAssumeCapacity(.{
            .count = 1,
            .inst = .{
                .inst_id = weapon_index.instId(),
                .inst_impl = .{ .weapon = .{
                    .inst_id = weapon_index.instId(),
                    .template_id = weapon.template_id,
                    .exp = weapon.exp,
                    .weapon_lv = weapon.weapon_lv,
                    .refine_lv = weapon.refine_lv,
                    .breakthrough_lv = weapon.breakthrough_lv,
                    .attach_gem_id = weapon.attach_gem_id,
                    .equip_char_id = if (char_bag.data.charIndexWithWeapon(weapon_index)) |char_index|
                        char_index.objectId()
                    else
                        0,
                } },
            },
        });
    }

    var special_depot: pb.SCD_ITEM_DEPOT = .init;
    for (assets.str_to_num_dicts.item_id.dic.map.keys()) |item_id| {
        if (std.mem.find(u8, item_id, "ticketgacha") != null or
            std.mem.find(u8, item_id, "ticketweaponbox") != null or
            std.mem.find(u8, item_id, "gachabyproducts") != null)
        {
            try special_depot.stackable_items.append(arena.interface, .{
                .key = item_id,
                .value = 9_999,
            });
        }
    }

    try item_bag_scope_sync.depot.append(arena.interface, .{ .key = 1, .value = weapon_depot });
    try item_bag_scope_sync.depot.append(arena.interface, .{ .key = 4, .value = special_depot });
    try item_bag_scope_sync.depot.append(arena.interface, .{ .key = 10, .value = special_depot });
    try session.send(item_bag_scope_sync);
}
