-- Shared helpers for the companion mods. Detects Mobs Redo and VoxeLibre
-- mcl_mobs through their public tables and methods. Other mob systems are
-- left alone.

mobs_compat = {}

-- Per-step flags stay off the luaentity so mcl_mobs does not save them.
local grounded_flag = setmetatable({}, {__mode = "k"})
local box_cache = setmetatable({}, {__mode = "k"})

local function mcl_api()
	if core.get_modpath("mcl_mobs") then
		return rawget(_G, "mcl_mobs")
	end
	return nil
end

function mobs_compat.is_redo_def(def)
	return def and def.yaw_to_pos and def.set_velocity
		and def.run_velocity and def.walk_velocity
end

function mobs_compat.is_mcl_def(name, def)
	local api = mcl_api()
	if not api or not api.registered_mobs or not name or not def then
		return false
	end
	if def.yaw_to_pos then
		return false
	end
	return api.registered_mobs[name] ~= nil
		and def.set_velocity and def.run_velocity and def.walk_velocity
end

function mobs_compat.is_supported_def(name, def)
	return mobs_compat.is_redo_def(def) or mobs_compat.is_mcl_def(name, def)
end

function mobs_compat.is_mcl_entity(self)
	return self and not self.yaw_to_pos
		and mobs_compat.is_mcl_def(self.name, core.registered_entities[self.name])
end

function mobs_compat.set_grounded(self, grounded)
	if self then
		grounded_flag[self] = grounded and true or false
	end
end

function mobs_compat.collisionbox(self)
	if self.prop and self.prop.collisionbox then
		return self.prop.collisionbox
	end
	if self.base_colbox then
		return self.base_colbox
	end
	local cached = box_cache[self]
	if cached then
		return cached
	end
	local def = self.name and core.registered_entities[self.name]
	if def and def.initial_properties and def.initial_properties.collisionbox then
		box_cache[self] = def.initial_properties.collisionbox
		return box_cache[self]
	end
	if self.object then
		local prop = self.object:get_properties()
		if prop and prop.collisionbox then
			box_cache[self] = prop.collisionbox
			return prop.collisionbox
		end
	end
	return {-0.3, 0, -0.3, 0.3, 1.8, 0.3}
end

function mobs_compat.grounded(self)
	if self.touching_ground then
		return true
	end
	if grounded_flag[self] then
		return true
	end
	if self._grounded then
		return true
	end
	return false
end

function mobs_compat.face_pos(self, target)
	if not self or not target or not self.object then return end
	local pos = self.object:get_pos()
	if not pos then return end
	if self.yaw_to_pos then
		self:yaw_to_pos(target, 0, 0)
		return
	end
	local dx = target.x - pos.x
	local dz = target.z - pos.z
	if self.turn_in_direction then
		self:turn_in_direction(dx, dz, 0)
	elseif self.set_yaw then
		local yaw = core.dir_to_yaw({x = dx, y = 0, z = dz}) - (self.rotate or 0)
		self:set_yaw(yaw, 0)
	end
	-- set_yaw only stores a target for the next step. Face now so this
	-- step's movement heads toward the waypoint.
	if dx ~= 0 or dz ~= 0 then
		local yaw = core.dir_to_yaw({x = dx, y = 0, z = dz}) - (self.rotate or 0)
		self.object:set_yaw(yaw)
	end
end

function mobs_compat.set_speed(self, speed)
	if not self or not self.object then return end
	speed = speed or 0
	if self.yaw_to_pos and self.set_velocity then
		self:set_velocity(speed)
		return
	end
	-- Native mcl walking passes run/walk speed into set_velocity, which
	-- applies the 0.4 acceleration factor. Use that same path.
	if self.set_velocity then
		self:set_velocity(speed)
	end
end

function mobs_compat.stop(self)
	mobs_compat.set_speed(self, 0)
end

function mobs_compat.animate(self, name)
	if self and self.set_animation then
		self:set_animation(name)
	end
end

function mobs_compat.jump(self)
	if self and self.do_jump then
		self:do_jump()
	end
end

function mobs_compat.flying(self)
	return self and (self.fly or self.swims)
end

function mobs_compat.mcl_chase_speed(self)
	local base = self.stamina_base_run or self.run_velocity or 1
	if self.stamina_state == "sprint" and self.stamina_traits then
		return base * self.stamina_traits.sprint
	end
	if self.stamina_state == "winded" and self.stamina_traits then
		return base * self.stamina_traits.winded
	end
	return self.run_velocity or base
end

function mobs_compat.mcl_follow_speed(self)
	return self.follow_velocity or self.walk_velocity or 1
end

function mobs_compat.mcl_follow_stop(self)
	-- mcl_mobs stops a follower when closer than 3 nodes.
	return 3
end

-- Knockback, riding, sitting, leads, and suspended mobs keep native control.
function mobs_compat.mcl_busy(self)
	if not self then return true end
	if (self.pause_timer or 0) > 0 or self._kb_turn then return true end
	if self.driver then return true end
	if self.order == "sit" or self.state == "sit" then return true end
	if self.object and self.object:get_attach() then return true end
	if self.player_in_active_range and not self:player_in_active_range() then
		return true
	end
	return false
end

function mobs_compat.mcl_immobile(self)
	if not self then return true end
	if self.noyaw then return true end
	local walk = self.walk_velocity or 0
	local run = self.run_velocity or 0
	return walk <= 0 and run <= 0
end

function mobs_compat.mcl_ranged_busy(self, target_pos)
	if not self or not target_pos then return false end
	local kind = self.attack_type
	if kind ~= "shoot" and kind ~= "dogshoot" then
		return false
	end
	local pos = self.object and self.object:get_pos()
	if not pos then return false end
	local eye = {x = pos.x, y = pos.y + 1.2, z = pos.z}
	local aim = {x = target_pos.x, y = target_pos.y + 1.2, z = target_pos.z}
	return core.line_of_sight(eye, aim)
end

function mobs_compat.holding_attack(self, pos, target)
	if not self or self.attack_type ~= "explode" then
		return false
	end
	if self.fuse then
		return true
	end
	if not pos or not target then
		return false
	end
	local dx = target.x - pos.x
	local dz = target.z - pos.z
	local reach = (self.reach or 3) + 1
	return (dx * dx + dz * dz) <= reach * reach
end

function mobs_compat.opens_doors(self)
	return self and (self.type == "monster" or self.type == "npc")
end

function mobs_compat.stock_hp_max(def)
	if not def or not def.initial_properties then return nil end
	return def.initial_properties.hp_max
end

local function copy_props(props)
	local out = {}
	for key, value in pairs(props) do
		out[key] = value
	end
	return out
end

-- Give this mob its own health limits. The species definition table is shared.
function mobs_compat.set_instance_hp_max(self, max_hp)
	if not self or not self.initial_properties then return end
	local def = self.name and core.registered_entities[self.name]
	if def and self.initial_properties == def.initial_properties then
		self.initial_properties = copy_props(self.initial_properties)
	end
	self.initial_properties.hp_max = max_hp
	if self.initial_properties.hp_min and self.initial_properties.hp_min > max_hp then
		self.initial_properties.hp_min = max_hp
	end
end

function mobs_compat.apply_health(self, max_hp, fill)
	if not self or not self.object or not self.object:get_pos() then
		return false
	end
	self.object:set_properties({hp_max = max_hp})
	self.prop = self.object:get_properties()
	self.hp_max = max_hp
	if mobs_compat.is_mcl_entity(self) then
		mobs_compat.set_instance_hp_max(self, max_hp)
	end
	if self.hp_min and self.hp_min > max_hp then
		self.hp_min = max_hp
	end
	if fill then
		self.health = max_hp
	elseif self.health and self.health > max_hp then
		self.health = max_hp
	end
	if self.update_tag then
		self:update_tag()
	end
	return true
end
