-- Mobs Sight: lets Mobs Redo mobs see through glass, panes, bars, and fences.
-- Attacks still need a physically clear line. Stock Mobs Redo is not modified.

local settings = core.settings

local enabled = settings:get_bool("mobs_sight_enable") ~= false

local function split_names(text)
	local names = {}
	if not text or text == "" then return names end
	local parts = text:split(",")
	local i, name
	for i = 1, #parts do
		name = parts[i]:trim()
		if name ~= "" then names[name] = true end
	end
	return names
end

local extra_nodes = split_names(settings:get("mobs_sight_extra_nodes"))
local opaque_nodes = split_names(settings:get("mobs_sight_opaque_nodes"))
local see_cache = {}

local original_los
local original_do_states
local original_general_attack
local custom_los = {}
local custom_do_states = {}
local custom_general_attack = {}

local function node_name_part(name)
	local colon = string.find(name, ":", 1, true)
	if not colon then return name end
	return string.sub(name, colon + 1)
end

-- Match a whole underscore-separated token, so "bar" does not match "barn".
local function has_token(part, token)
	if part == token then return true end
	local n = #token
	if string.sub(part, 1, n + 1) == token .. "_" then return true end
	if string.sub(part, -(n + 1)) == "_" .. token then return true end
	return string.find(part, "_" .. token .. "_", 1, true) ~= nil
end

local function group_on(def, group)
	return def.groups and (def.groups[group] or 0) > 0
end

-- Stairs, slabs, trapdoors, chests, and ordinary doors stay opaque.
local function always_opaque(def)
	return group_on(def, "stair") or group_on(def, "slab")
		or group_on(def, "trapdoor")
end

local function glass_drawtype(def)
	local drawtype = def.drawtype
	return drawtype == "glasslike" or drawtype == "glasslike_framed"
		or drawtype == "glasslike_framed_optional"
end

local function clear_door(name, def)
	if not group_on(def, "door") then return false end
	local part = node_name_part(name)
	return has_token(part, "glass") or has_token(part, "bar")
end

local function compute_see_through(name)
	if opaque_nodes[name] then return false end
	if extra_nodes[name] then return true end
	local def = core.registered_nodes[name]
	if not def then return false end
	if always_opaque(def) then return false end
	if glass_drawtype(def) then return true end
	if group_on(def, "pane") or group_on(def, "fence") then return true end
	if clear_door(name, def) then return true end
	return false
end

local function is_see_through(name)
	local cached = see_cache[name]
	if cached ~= nil then return cached end
	local result = compute_see_through(name)
	see_cache[name] = result
	return result
end

-- Same raycast as Mobs Redo, except see-through walkable nodes do not block.
local function visual_line_of_sight(pos1, pos2)
	local rays = core.raycast(pos1, pos2, false, false)
	for pointed in rays do
		if pointed.type == "node" then
			local name = core.get_node(pointed.under).name
			local def = core.registered_nodes[name]
			if def and def.walkable and not is_see_through(name) then
				return
			end
		end
	end
	return true
end

-- Stock Mobs Redo check: any walkable node blocks the ray.
local function physical_line_of_sight(pos1, pos2)
	local rays = core.raycast(pos1, pos2, false, false)
	for pointed in rays do
		if pointed.type == "node" then
			local def = core.registered_nodes[core.get_node(pointed.under).name]
			if def and def.walkable then return end
		end
	end
	return true
end

local function dist_sq(a, b)
	local dx = a.x - b.x
	local dy = a.y - b.y
	local dz = a.z - b.z
	return dx * dx + dy * dy + dz * dz
end

local function is_redo_def(def)
	if not def or not mobs or not mobs.mob_class then return false end
	local mt = getmetatable(def)
	return mt ~= nil and mt.__index == mobs.mob_class
end

local function temp_of(self)
	self.temp = self.temp or {}
	return self.temp
end

-- Stock melee calls line_of_sight(victim_eye, mob_eye). Detection and chase
-- call it from the mob toward the target.
local function is_melee_los_call(self, pos1, pos2)
	if self.state ~= "attack" or not self.attack or not pos1 or not pos2 then
		return false
	end
	local s = self.object:get_pos()
	local p = self.attack.get_pos and self.attack:get_pos()
	if not s or not p then return false end
	return dist_sq(pos1, p) < dist_sq(pos1, s) and dist_sq(pos2, s) < dist_sq(pos2, p)
end

local function chase_points(self)
	if not self.attack or not self.attack.get_pos then return nil end
	local p = self.attack:get_pos()
	local s = self.object:get_pos()
	if not p or not s then return nil end
	local ey = (self.base_colbox and self.base_colbox[5] or 1) * 0.9
	return {x = s.x, y = s.y + ey, z = s.z}, {x = p.x, y = p.y + 0.5, z = p.z}
end

-- Exact stock melee ray from api.lua: collision-box eye to collision-box eye.
local function melee_points(self)
	if not self.attack or not self.attack.get_pos then return nil end
	local p = self.attack:get_pos()
	local s = self.object:get_pos()
	if not p or not s then return nil end
	local s2 = {x = s.x, y = s.y, z = s.z}
	local p2 = {x = p.x, y = p.y, z = p.z}
	local cbox = (self.prop and self.prop.collisionbox) or self.base_colbox
		or {-0.3, 0, -0.3, 0.3, 1.7, 0.3}
	s2.y = s2.y + cbox[2] + ((cbox[5] - cbox[2]) * 0.9)
	local props = self.attack.get_properties and self.attack:get_properties()
	cbox = props and props.collisionbox or {0, 0, 0, 0, 1.7, 0}
	p2.y = p2.y + cbox[2] + ((cbox[5] - cbox[2]) * 0.9)
	return s2, p2
end

local function shoot_points(self)
	if not self.attack or not self.attack.get_pos then return nil end
	local p = self.attack:get_pos()
	local s = self.object:get_pos()
	if not p or not s then return nil end
	local pcb = (self.prop and self.prop.collisionbox) or self.base_colbox
		or {-0.3, 0, -0.3, 0.3, 1.7, 0.3}
	local props = self.attack.get_properties and self.attack:get_properties()
	local scb = props and props.collisionbox
	s.y = s.y + (pcb[2] + pcb[5]) / 2 + (self.shoot_offset or 0)
	p.y = p.y + (scb and (scb[2] + scb[5]) / 2 or 0.5)
	return s, p
end

local function horiz_dist(self)
	if not self.attack or not self.attack.get_pos then return 999 end
	local p = self.attack:get_pos()
	local s = self.object:get_pos()
	if not p or not s then return 999 end
	local dx = p.x - s.x
	local dy = p.y - s.y
	local dz = p.z - s.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Custom attacks must not fire through glass. Opaque walls keep stock timing:
-- Mobs Redo still calls custom_attack before the melee sight check.
local function skip_blocked_custom(self, ignored, pos)
	return false
end

local function restore_attack_gates(self, gates)
	if not gates then return end
	if self.custom_attack == skip_blocked_custom then
		self.custom_attack = gates.custom_attack
	end
	if gates.reach_gated and self.reach == -1 then
		self.reach = gates.reach
	end
	if gates.shoot_gated and self.shoot_chance == 0 then
		self.shoot_chance = gates.shoot_chance
	end
end

local function wants_shoot_gate(self)
	return self.attack_type == "shoot" or self.attack_type == "dogshoot"
end

-- Gate melee custom attacks, explosion fuses, and shots only when close
-- enough to matter. Melee uses the stock melee ray, not the chase ray.
local function apply_attack_gates(self)
	if self.state ~= "attack" or not self.attack then return nil end

	local dist = horiz_dist(self)
	local reach = self.reach or 3
	local near_melee = dist <= reach + 0.6
	local explode = self.attack_type == "explode"
	local shoot = wants_shoot_gate(self)
	if not near_melee and not explode and not shoot then return nil end

	local gates = {
		custom_attack = self.custom_attack,
		reach = self.reach,
		shoot_chance = self.shoot_chance
	}
	local gated = false

	if near_melee then
		local s2, p2 = melee_points(self)
		if s2 and not physical_line_of_sight(p2, s2)
				and visual_line_of_sight(p2, s2) then
			self.custom_attack = skip_blocked_custom
			gated = true
		end
	end

	if explode and dist <= reach + 0.6 then
		local from, to = chase_points(self)
		if from and not physical_line_of_sight(from, to) then
			-- Fuse start needs dist <= reach. A negative reach keeps the fuse
			-- off and resets it when the mob allows a fuse reset.
			self.reach = -1
			gates.reach_gated = true
			gated = true
		end
	end

	if shoot then
		local timer = (self.temp and self.temp.shoot_timer) or 0
		if timer + 0.25 >= (self.shoot_interval or 2) then
			local from, to = shoot_points(self)
			if from and not physical_line_of_sight(from, to) then
				self.shoot_chance = 0
				gates.shoot_gated = true
				gated = true
			end
		end
	end

	if not gated then return nil end
	return gates
end

local function clear_blocked(self)
	temp_of(self).sight_blocked_since = nil
end

local function give_up_if_blocked(self)
	if self.state ~= "attack" or not self.attack then
		clear_blocked(self)
		return
	end

	local temp = temp_of(self)
	local now = core.get_us_time() / 1000000
	if temp.sight_next_check and now < temp.sight_next_check then return end
	temp.sight_next_check = now + 0.4

	local from, to = chase_points(self)
	if not from then
		clear_blocked(self)
		return
	end
	if physical_line_of_sight(from, to) or not visual_line_of_sight(from, to) then
		clear_blocked(self)
		return
	end
	-- Pathfinding is walking around the barrier; keep tracking.
	if self.pathfinding_state == "path" then
		clear_blocked(self)
		return
	end
	temp.sight_blocked_since = temp.sight_blocked_since or now
	if now - temp.sight_blocked_since > (self.attack_patience or 18) then
		temp.sight_ignore = self.attack
		clear_blocked(self)
		self:stop_attack()
	end
end

local function still_ignoring(self)
	local temp = temp_of(self)
	local target = temp.sight_ignore
	if not target or not target.get_pos or not target:get_pos() then
		temp.sight_ignore = nil
		return false
	end
	local s = self.object:get_pos()
	local p = target:get_pos()
	if not s or not p then
		temp.sight_ignore = nil
		return false
	end
	local view = self.view_range or 10
	if dist_sq(s, p) > view * view then
		temp.sight_ignore = nil
		return false
	end
	local ey = (self.base_colbox and self.base_colbox[5] or 1) * 0.9
	local from = {x = s.x, y = s.y + ey, z = s.z}
	local to = {x = p.x, y = p.y + 0.5, z = p.z}
	if not visual_line_of_sight(from, to) then
		temp.sight_ignore = nil
		return false
	end
	if physical_line_of_sight(from, to) then
		temp.sight_ignore = nil
		return false
	end
	return true
end

local function hooked_line_of_sight(self, pos1, pos2, ...)
	if not enabled then
		return original_los(self, pos1, pos2, ...)
	end
	if is_melee_los_call(self, pos1, pos2) then
		return physical_line_of_sight(pos1, pos2)
	end
	return visual_line_of_sight(pos1, pos2)
end

local function hooked_general_attack(self, ...)
	if enabled and still_ignoring(self) then return end
	return original_general_attack(self, ...)
end

local function hooked_do_states(self, dtime, ...)
	if not enabled then
		return original_do_states(self, dtime, ...)
	end
	local gates = apply_attack_gates(self)
	local result = original_do_states(self, dtime, ...)
	restore_attack_gates(self, gates)
	give_up_if_blocked(self)
	return result
end

local function wrapped_custom_los(self, pos1, pos2, ...)
	local orig = custom_los[self.name]
	if not enabled then
		return orig(self, pos1, pos2, ...)
	end
	if is_melee_los_call(self, pos1, pos2) then
		return physical_line_of_sight(pos1, pos2)
	end
	return orig(self, pos1, pos2, ...)
end

local function wrapped_custom_general_attack(self, ...)
	if enabled and still_ignoring(self) then return end
	return custom_general_attack[self.name](self, ...)
end

local function wrapped_custom_do_states(self, dtime, ...)
	if not enabled then
		return custom_do_states[self.name](self, dtime, ...)
	end
	local gates = apply_attack_gates(self)
	local result = custom_do_states[self.name](self, dtime, ...)
	restore_attack_gates(self, gates)
	give_up_if_blocked(self)
	return result
end

local function hook_class()
	local class = mobs.mob_class
	if not class or class.sight_hooked then return end
	class.sight_hooked = true
	original_los = class.line_of_sight
	original_do_states = class.do_states
	original_general_attack = class.general_attack
	class.line_of_sight = hooked_line_of_sight
	class.general_attack = hooked_general_attack
	class.do_states = hooked_do_states
end

-- Only Mobs Redo mobs. Foreign APIs such as VoxeLibre mcl_mobs also expose
-- run_velocity and do_states, but they are not mobs.mob_class descendants.
local function wrap_redo_overrides(name, def)
	if def.line_of_sight and def.line_of_sight ~= original_los
			and def.line_of_sight ~= hooked_line_of_sight then
		custom_los[name] = def.line_of_sight
		def.line_of_sight = wrapped_custom_los
	elseif def.line_of_sight == original_los then
		def.line_of_sight = hooked_line_of_sight
	end
	if def.do_states and def.do_states ~= original_do_states
			and def.do_states ~= hooked_do_states then
		custom_do_states[name] = def.do_states
		def.do_states = wrapped_custom_do_states
	elseif def.do_states == original_do_states then
		def.do_states = hooked_do_states
	end
	if def.general_attack and def.general_attack ~= original_general_attack
			and def.general_attack ~= hooked_general_attack then
		custom_general_attack[name] = def.general_attack
		def.general_attack = wrapped_custom_general_attack
	elseif def.general_attack == original_general_attack then
		def.general_attack = hooked_general_attack
	end
end

core.register_on_mods_loaded(function()
	hook_class()

	local count = 0
	for name, def in pairs(core.registered_entities) do
		if is_redo_def(def) then
			wrap_redo_overrides(name, def)
			count = count + 1
		end
	end

	core.log("action", "[mobs_sight] watching " .. count .. " mob types")
end)
