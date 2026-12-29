-- Live test for a 1-wide fast mob: around a 1-wide hole, up stairs,
-- around a wall while inside reach, and a do_custom freeze that stays put.

local world = core.get_worldpath()
local dir = world .. "/wide_mob_test"
local PLAYER = "tester"
local MOB = "wide_mob_test:wide_mob"

core.mkdir(dir)

local function write_file(path, text)
	local f = io.open(path, "w")
	if f then
		f:write(text)
		f:close()
	end
end

local function append_result(line)
	local f = io.open(dir .. "/results.txt", "a")
	if f then
		f:write(line .. "\n")
		f:close()
	end
	core.log("action", "[wide_mob_test] " .. line)
end

local function fail(msg)
	append_result("FAIL " .. msg)
	write_file(dir .. "/done.txt", "fail\n")
end

local function pass(msg)
	append_result("PASS " .. msg)
end

mobs:register_mob(MOB, {
	type = "monster",
	attack_type = "dogfight",
	attack_players = true,
	passive = false,
	hp_min = 20,
	hp_max = 20,
	armor = 100,
	damage = 0,
	reach = 2,
	view_range = 16,
	walk_velocity = 1.5,
	run_velocity = 5.5,
	jump = true,
	jump_height = 4,
	stepheight = 1.1,
	walk_chance = 0,
	collisionbox = {-0.5, 0, -0.5, 0.5, 1, 0.5},
	selectionbox = {-0.5, 0, -0.5, 0.5, 1, 0.5},
	visual = "cube",
	visual_size = {x = 1, y = 1, z = 1},
	textures = {{"default_stone.png"}, {"default_stone.png"}, {"default_stone.png"},
		{"default_stone.png"}, {"default_stone.png"}, {"default_stone.png"}},
	water_damage = 0,
	lava_damage = 0,
	light_damage = 0,
	fall_damage = 0,
	do_custom = function(self, dtime)
		if not self.freeze_now then
			return true
		end
		local v = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		self.object:set_velocity({x = 0, y = v.y, z = 0})
		return false
	end
})

local function set_node(data, a, x, y, z, cid)
	data[a:index(x, y, z)] = cid
end

local function fill_ground(data, a, p1, p2, grass, air)
	local x, y, z
	for z = p1.z, p2.z do
		for x = p1.x, p2.x do
			for y = p1.y, p2.y do
				set_node(data, a, x, y, z, (y == 0) and grass or air)
			end
		end
	end
end

local function build_map(kind)
	local p1 = {x = -20, y = -2, z = -20}
	local p2 = {x = 20, y = 10, z = 20}
	local vm = core.get_voxel_manip()
	local e1, e2 = vm:read_from_map(p1, p2)
	local a = VoxelArea:new({MinEdge = e1, MaxEdge = e2})
	local data = vm:get_data()
	local grass = core.get_content_id("default:dirt_with_grass")
	local air = core.get_content_id("air")
	local stone = core.get_content_id("default:stone")
	local x, y, z, i
	fill_ground(data, a, p1, p2, grass, air)
	if kind == "hole" then
		for z = -6, 6 do
			for y = 1, 3 do
				if z ~= 0 then
					set_node(data, a, 4, y, z, stone)
				end
			end
		end
	elseif kind == "stairs" then
		for z = -2, 2 do
			for y = 1, 5 do
				for x = -2, 2 do
					set_node(data, a, x, y, z, stone)
				end
			end
		end
		for i = 1, 5 do
			x = -2 - i
			for y = 1, 5 - i do
				for z = -2, 2 do
					set_node(data, a, x, y, z, stone)
				end
			end
		end
	elseif kind == "wall" then
		for z = -1, 1 do
			for y = 1, 3 do
				set_node(data, a, 1, y, z, stone)
			end
		end
	end
	vm:set_data(data)
	vm:write_to_map()
	vm:update_map()
end

local function find_mob()
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 2, z = 0}, 40)) do
		local ent = obj:get_luaentity()
		if ent and ent.name == MOB then
			return ent
		end
	end
	return nil
end

local function clear_mobs()
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 2, z = 0}, 40)) do
		local ent = obj:get_luaentity()
		if ent and ent.name == MOB then
			obj:remove()
		end
	end
end

local function spawn_mob(pos, player, reach)
	clear_mobs()
	local obj = core.add_entity(pos, MOB)
	local ent = obj and obj:get_luaentity()
	if not ent then return nil end
	ent.damage = 0
	ent.light_damage = 0
	ent.reach = reach or 2
	ent:do_attack(player)
	return ent
end

local finished = false
local wait = 0
local ready_at = nil
local built = false
local phase = "hole"
local phase_t = 0
local last_pos = nil
local stuck_time = 0
local max_stuck = 0
local freeze_start = nil
local freeze_moved = 0
local spawned = false

core.register_on_joinplayer(function(player)
	if player:get_player_name() == PLAYER then
		player:set_armor_groups({immortal = 1})
		player:set_pos({x = 0, y = 2.5, z = 0})
	end
end)

local function begin_phase(name, player)
	phase = name
	phase_t = 0
	last_pos = nil
	stuck_time = 0
	max_stuck = 0
	spawned = false
	if name == "hole" then
		build_map("hole")
		player:set_pos({x = 8, y = 0.5, z = 0})
	elseif name == "stairs" then
		build_map("stairs")
		player:set_pos({x = 2.4, y = 5.5, z = 0})
	elseif name == "wall" then
		build_map("wall")
		player:set_pos({x = 2.5, y = 0.5, z = 0})
	elseif name == "freeze_settle" or name == "freeze" then
		player:set_pos({x = 2.5, y = 0.5, z = 0})
	end
end

core.register_globalstep(function(dtime)
	if finished then return end
	wait = wait + dtime
	core.set_timeofday(0.5)

	if not built then
		if wait < 1 then return end
		core.load_area({x = -20, y = -2, z = -20}, {x = 20, y = 10, z = 20})
		build_map("hole")
		built = true
		return
	end

	local player = core.get_player_by_name(PLAYER)
	if not player then
		if wait > 60 then
			fail("player did not join")
			finished = true
		end
		return
	end
	player:set_hp(20)
	player:set_armor_groups({immortal = 1})

	if not ready_at then
		ready_at = wait
		begin_phase("hole", player)
		return
	end
	if wait < ready_at + 1 then return end

	if not spawned and (phase == "hole" or phase == "stairs" or phase == "wall") then
		local pos = {x = 0, y = 1.6, z = 0}
		local reach = 2
		if phase == "stairs" then
			pos = {x = 5.6, y = 1.6, z = 0}
		elseif phase == "wall" then
			pos = {x = 0, y = 1.6, z = 0}
			reach = 4
		end
		if not spawn_mob(pos, player, reach) then
			fail("could not spawn wide mob")
			finished = true
			return
		end
		spawned = true
		return
	end

	local ent = find_mob()
	if not ent and phase ~= "freeze_settle" and phase ~= "freeze" then
		fail("wide mob disappeared")
		finished = true
		return
	end
	local pos = ent and ent.object:get_pos()
	local ppos = player:get_pos()
	phase_t = phase_t + dtime

	if phase == "hole" or phase == "wall" then
		if phase == "hole" then
			player:set_pos({x = 8, y = 0.5, z = 0})
		else
			player:set_pos({x = 2.5, y = 0.5, z = 0})
			ent.reach = 4
		end
		ent:do_attack(player)
		if last_pos then
			local dx = pos.x - last_pos.x
			local dz = pos.z - last_pos.z
			local moved = math.sqrt(dx * dx + dz * dz)
			if moved / math.max(dtime, 0.001) < 0.45 then
				stuck_time = stuck_time + dtime
				if stuck_time > max_stuck then max_stuck = stuck_time end
			else
				stuck_time = 0
			end
		end
		last_pos = {x = pos.x, z = pos.z}
		local dist = math.sqrt((pos.x - ppos.x) ^ 2 + (pos.z - ppos.z) ^ 2)
		if phase == "hole" and dist < 2.2 and pos.x > 5 then
			pass("wide mob reached player around the 1-wide hole")
			begin_phase("stairs", player)
			return
		end
		if phase == "wall" and pos.x > 1.6 and dist < 2.2 then
			pass("wide mob pathed around wall while inside reach")
			begin_phase("freeze_settle", player)
			ent.freeze_now = true
			return
		end
		if max_stuck >= 4 then
			fail(phase .. " stuck for " .. string.format("%.1f", max_stuck)
				.. "s at x=" .. string.format("%.2f", pos.x)
				.. " z=" .. string.format("%.2f", pos.z))
			finished = true
			return
		end
		if phase_t > 22 then
			fail(phase .. " did not reach player, dist=" .. string.format("%.2f", dist)
				.. " x=" .. string.format("%.2f", pos.x)
				.. " z=" .. string.format("%.2f", pos.z))
			finished = true
		end
		return
	end

	if phase == "stairs" then
		player:set_pos({x = 2.4, y = 5.5, z = 0})
		ent:do_attack(player)
		if pos.y >= 5.2 then
			pass("wide mob climbed stairs")
			begin_phase("wall", player)
			return
		end
		if phase_t > 22 then
			fail("wide mob did not climb stairs, y=" .. string.format("%.2f", pos.y)
				.. " x=" .. string.format("%.2f", pos.x)
				.. " path=" .. tostring(ent.pathfinding_state))
			finished = true
		end
		return
	end

	if phase == "freeze_settle" then
		player:set_pos({x = 2.5, y = 0.5, z = 0})
		ent.freeze_now = true
		ent.state = "attack"
		ent.attack = player
		if phase_t >= 0.4 then
			freeze_start = {x = pos.x, y = pos.y, z = pos.z}
			phase = "freeze"
			phase_t = 0
		end
		return
	end

	if phase == "freeze" then
		player:set_pos({x = 2.5, y = 0.5, z = 0})
		ent.freeze_now = true
		ent.state = "attack"
		ent.attack = player
		local dx = pos.x - freeze_start.x
		local dz = pos.z - freeze_start.z
		local moved = math.sqrt(dx * dx + dz * dz)
		if moved > freeze_moved then freeze_moved = moved end
		if phase_t >= 3 then
			if freeze_moved > 0.15 then
				fail("frozen mob moved " .. string.format("%.2f", freeze_moved))
				finished = true
				return
			end
			pass("frozen do_custom mob stayed put")
			pass("wide mob pathfinding regression complete")
			write_file(dir .. "/done.txt", "pass\n")
			finished = true
		end
	end
end)
