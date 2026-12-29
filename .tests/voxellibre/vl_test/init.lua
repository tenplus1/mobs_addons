-- Live VoxeLibre checks. The scenario name is read from vl_test/scenario.txt.

local world = core.get_worldpath()
local dir = world .. "/vl_test"
local PLAYER = "tester"
local ZOMBIE = "mobs_mc:zombie"
local REDO = "mobs_monster:tree_monster"

core.mkdir(dir)

local function read_file(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

local function write_file(path, text)
	local f = io.open(path, "w")
	if f then
		f:write(text)
		f:close()
	end
end

local function append_result(line)
	local prev = read_file(dir .. "/results.txt") or ""
	write_file(dir .. "/results.txt", prev .. line .. "\n")
	core.log("action", "[vl_test] " .. line)
end

local function scenario_name()
	local text = read_file(dir .. "/scenario.txt") or "wall\n"
	local nl = text:find("\n", 1, true)
	if nl then
		return text:sub(1, nl - 1)
	end
	return text
end

local scenario = scenario_name()
local built = false
local spawned = false
local finished = false
local join_time = nil
local mob_obj = nil
local redo_obj = nil
local saw_sprint = false
local saw_winded = false
local max_speed = 0
local min_chase_speed = 99

local function set_stone(x, y, z)
	core.set_node({x = x, y = y, z = z}, {name = "mcl_core:stone"})
end

local function set_air(x, y, z)
	core.set_node({x = x, y = y, z = z}, {name = "air"})
end

local function fill_floor()
	local x, z, y
	for x = -12, 20 do
		for z = -8, 8 do
			set_stone(x, 0, z)
			for y = 1, 8 do
				set_air(x, y, z)
			end
		end
	end
end

local function build_wall()
	local z, y
	for z = -3, 3 do
		for y = 1, 3 do
			set_stone(4, y, z)
		end
	end
end

local function build_stairs()
	local i, y, z
	for i = 1, 4 do
		for y = 1, i do
			for z = -1, 1 do
				set_stone(4 + i, y, z)
			end
		end
	end
	for z = -1, 1 do
		set_stone(9, 4, z)
		set_stone(10, 4, z)
	end
end

local function build_far_stairs()
	local x, y, z, i
	for x = -2, 2 do
		for z = -2, 2 do
			for y = 1, 4 do
				set_stone(x, y, z)
			end
		end
	end
	for i = 1, 4 do
		x = -2 - i
		for y = 1, 4 - i do
			for z = -1, 1 do
				set_stone(x, y, z)
			end
		end
	end
end

local function place_door(name)
	core.set_node({x = 4, y = 1, z = 0}, {name = name .. "_b_1", param2 = 1})
	core.set_node({x = 4, y = 2, z = 0}, {name = name .. "_t_1", param2 = 1})
end

local function build_door_room()
	local z, y
	for z = -4, 4 do
		for y = 1, 3 do
			if not (z == 0 and (y == 1 or y == 2)) then
				set_stone(4, y, z)
			end
		end
	end
	for z = -4, 4 do
		for y = 1, 3 do
			set_stone(-2, y, z)
			set_stone(10, y, z)
		end
	end
	local x
	for x = -2, 10 do
		for y = 1, 3 do
			set_stone(x, y, -4)
			set_stone(x, y, 4)
		end
	end
end

local function build_map()
	if built then return end
	built = true
	core.load_area({x = -16, y = -2, z = -12}, {x = 24, y = 12, z = 12})
	fill_floor()
	if scenario == "wall" or scenario == "stock_wall" or scenario == "all" or scenario == "coexist" then
		build_wall()
	elseif scenario == "stairs" or scenario == "stock_stairs" then
		build_stairs()
	elseif scenario == "far_stairs" then
		build_far_stairs()
	elseif scenario == "door_wood" or scenario == "door_iron" or scenario == "door_disabled" then
		build_door_room()
		if scenario == "door_iron" then
			place_door("mcl_doors:iron_door")
		else
			place_door("mcl_doors:wooden_door")
		end
	end
end

local function player_hold_pos()
	if scenario == "stairs" or scenario == "stock_stairs" then
		return {x = 10, y = 5.1, z = 0}
	end
	if scenario == "far_stairs" then
		return {x = 0, y = 5.1, z = 0}
	end
	if scenario == "door_wood" or scenario == "door_iron" or scenario == "door_disabled" then
		return {x = 8, y = 1.1, z = 0}
	end
	if scenario == "stamina" then
		-- Keep the chase going so stamina can drain to winded.
		local mob = mob_obj and mob_obj:get_pos()
		if mob then
			return {x = mob.x + 10, y = 1.1, z = 0}
		end
		return {x = 12, y = 1.1, z = 0}
	end
	return {x = 8, y = 1.1, z = 0}
end

local function spawn_pos()
	if scenario == "far_stairs" then
		return {x = 5.5, y = 1.1, z = 0}
	end
	if scenario == "stairs" or scenario == "stock_stairs" then
		return {x = 2, y = 1.1, z = 0}
	end
	return {x = 0, y = 1.1, z = 0}
end

local function force_attack(obj, player)
	local ent = obj and obj:get_luaentity()
	if ent and ent.do_attack then
		ent:do_attack(player)
	end
end

local function horiz(a, b)
	local dx = a.x - b.x
	local dz = a.z - b.z
	return math.sqrt(dx * dx + dz * dz)
end

local function finish(ok, msg)
	if finished then return end
	finished = true
	if ok then
		append_result("PASS " .. scenario .. " " .. msg)
	else
		append_result("FAIL " .. scenario .. " " .. msg)
	end
	write_file(dir .. "/done.txt", ok and "ok\n" or "fail\n")
end

local function cmd(name, param)
	local def = core.registered_chatcommands[name]
	if not def then return false, "missing " .. name end
	return def.func(PLAYER, param)
end

core.register_on_joinplayer(function(player)
	core.set_timeofday(0)
	build_map()
	player:set_pos(player_hold_pos())
	join_time = 0
end)

core.register_globalstep(function(dtime)
	if join_time == nil or finished then return end
	join_time = join_time + dtime
	core.set_timeofday(0)
	local player = core.get_player_by_name(PLAYER)
	if not player then return end
	player:set_hp(20)
	local hold = player_hold_pos()
	player:set_pos(hold)

	if scenario == "health" then
		if join_time < 1.5 then return end
		local ok, msg = cmd("mobs_health", ZOMBIE .. " 40")
		if not ok then
			finish(false, "override failed: " .. tostring(msg))
			return
		end
		local obj = core.add_entity({x = 1, y = 1.1, z = 2}, ZOMBIE)
		local ent = obj and obj:get_luaentity()
		local props = obj and obj:get_properties()
		if not ent or not props or props.hp_max ~= 40 or ent.health ~= 40 then
			finish(false, "override spawn hp_max=" .. tostring(props and props.hp_max)
				.. " health=" .. tostring(ent and ent.health))
			return
		end
		ok, msg = cmd("mobs_health_spawn", ZOMBIE .. " 55")
		if not ok then
			finish(false, "spawn command failed: " .. tostring(msg))
			return
		end
		local found = false
		for _, other in ipairs(core.get_objects_inside_radius(player:get_pos(), 6)) do
			local e = other:get_luaentity()
			if e and e.name == ZOMBIE and e.health == 55 then
				found = true
			end
		end
		if not found then
			finish(false, "custom spawn health not found")
			return
		end
		finish(true, "health commands applied")
		return
	end

	if not spawned and join_time > 1.2 then
		spawned = true
		build_map()
		mob_obj = core.add_entity(spawn_pos(), ZOMBIE)
		force_attack(mob_obj, player)
		if scenario == "coexist" and core.registered_entities[REDO] then
			redo_obj = core.add_entity({x = 0, y = 1.1, z = 3}, REDO)
			local redo = redo_obj and redo_obj:get_luaentity()
			if redo then redo.damage = 0 end
			force_attack(redo_obj, player)
		end
		if not mob_obj then
			finish(false, "could not spawn zombie")
		end
	end

	if not spawned or not mob_obj then return end
	local ent = mob_obj:get_luaentity()
	local pos = mob_obj:get_pos()
	if not ent or not pos then
		finish(false, "zombie disappeared")
		return
	end
	if ent.state ~= "attack" then
		force_attack(mob_obj, player)
	end

	local vel = mob_obj:get_velocity() or {x = 0, z = 0}
	local speed = math.sqrt(vel.x * vel.x + vel.z * vel.z)
	if ent.stamina_state == "sprint" then saw_sprint = true end
	if ent.stamina_state == "winded" then saw_winded = true end
	if speed > max_speed then max_speed = speed end
	if ent.stamina_state == "winded" and speed > 0.2 and speed < min_chase_speed then
		min_chase_speed = speed
	end

	local reached = horiz(pos, hold) <= 2.6 and math.abs(pos.y - hold.y) <= 1.8
	local crossed = pos.x >= 5.2
	local door = core.get_node({x = 4, y = 1, z = 0}).name
	local door_open = door:sub(-3) == "b_2" or door:sub(-3) == "b_4"

	if scenario == "stamina" then
		if join_time > 14 then
			if saw_sprint and saw_winded then
				finish(true, string.format("sprint and winded max=%.2f", max_speed))
			else
				finish(false, "sprint=" .. tostring(saw_sprint) .. " winded=" .. tostring(saw_winded)
					.. " state=" .. tostring(ent.stamina_state))
			end
		end
		return
	end

	if scenario == "door_iron" or scenario == "door_disabled" then
		if join_time > 12 then
			if not reached and not door_open and pos.x < 4.2 then
				finish(true, "stopped door=" .. door .. " x=" .. string.format("%.2f", pos.x))
			else
				finish(false, "passed door=" .. door .. " x=" .. string.format("%.2f", pos.x))
			end
		end
		return
	end

	if scenario == "stock_wall" or scenario == "stock_stairs" then
		if reached then
			finish(true, string.format("reached t=%.1f", join_time))
		elseif join_time > 18 then
			finish(false, string.format("ended x=%.2f y=%.2f", pos.x, pos.y))
		end
		return
	end

	if reached or (scenario == "wall" or scenario == "all" or scenario == "coexist" or scenario == "door_wood") and crossed and reached then
		if scenario == "coexist" then
			local redo = redo_obj and redo_obj:get_luaentity()
			if not redo or not redo.stamina_state then
				finish(false, "redo mob was not wrapped")
				return
			end
		end
		finish(true, string.format("reached t=%.1f x=%.2f y=%.2f", join_time, pos.x, pos.y))
		return
	end

	local limit = 22
	if scenario == "far_stairs" or scenario == "stairs" or scenario == "coexist" then limit = 32 end
	if join_time > limit then
			finish(false, string.format("ended x=%.2f y=%.2f z=%.2f path=%s state=%s",
				pos.x, pos.y, pos.z, tostring(ent.pathfinding_state), tostring(ent.state)))
	end
end)
