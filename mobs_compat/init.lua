-- Shared helpers for the companion mods. Detects Mobs Redo and VoxeLibre
-- mcl_mobs through their public tables and methods. Other mob systems are
-- left alone.

mobs_compat = {}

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
	return self and not self.yaw_to_pos and mobs_compat.is_mcl_def(self.name, core.registered_entities[self.name])
end

function mobs_compat.collisionbox(self)
	if self.prop and self.prop.collisionbox then
		return self.prop.collisionbox
	end
	if self.base_colbox then
		return self.base_colbox
	end
	if self.object then
		local prop = self.object:get_properties()
		if prop and prop.collisionbox then
			return prop.collisionbox
		end
	end
	local def = self.name and core.registered_entities[self.name]
	if def and def.initial_properties and def.initial_properties.collisionbox then
		return def.initial_properties.collisionbox
	end
	return {-0.3, 0, -0.3, 0.3, 1.8, 0.3}
end

function mobs_compat.grounded(self)
	if self.touching_ground then
		return true
	end
	if self._mobs_addons_grounded then
		return true
	end
	if self._grounded then
		return true
	end
	return false
end

function mobs_compat.face_pos(self, target)
	if not self or not target then return end
	if self.yaw_to_pos then
		self:yaw_to_pos(target, 0, 0)
		return
	end
	if not self.object or not self.set_yaw then return end
	local pos = self.object:get_pos()
	if not pos then return end
	local yaw = core.dir_to_yaw({x = target.x - pos.x, y = 0, z = target.z - pos.z})
	yaw = yaw - (self.rotate or 0)
	self:set_yaw(yaw, 0)
end

function mobs_compat.set_speed(self, speed)
	if not self or not self.object then return end
	speed = speed or 0
	if self.yaw_to_pos and self.set_velocity then
		self:set_velocity(speed)
		return
	end
	local yaw = (self.object:get_yaw() or 0) + (self.rotate or 0)
	local vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
	self.object:set_velocity({
		x = math.sin(yaw) * -speed,
		y = vel.y,
		z = math.cos(yaw) * speed
	})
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

-- Ridden, attached, or sitting mobs keep their native controller.
function mobs_compat.busy(self)
	if not self then return true end
	if self.driver then return true end
	if self.order == "sit" or self.state == "sit" then return true end
	if self.object and self.object:get_attach() then return true end
	return false
end

-- Creepers and other exploding mobs keep native behaviour once they are close
-- enough to start a fuse.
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

function mobs_compat.apply_health(self, max_hp, fill)
	if not self or not self.object or not self.object:get_pos() then
		return false
	end
	self.object:set_properties({hp_max = max_hp})
	self.prop = self.object:get_properties()
	self.hp_max = max_hp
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
