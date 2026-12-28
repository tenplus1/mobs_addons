-- stamina_test: reusable live test harness for mob behaviour.
-- Reads harness/scenario.txt from the world folder, drives a real connected
-- player along a scripted route, logs mob data to harness/mob_log.csv,
-- and writes harness/done.txt when the scenario finishes.

local world = core.get_worldpath()
local dir = world .. "/harness"

local function read_file(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

local function write_file(path, text)
	local f = io.open(path, "w")
	if f then f:write(text) f:close() end
end

-- Scenario format, one item per line:
--   player_name <name>
--   spawn <entity> <x> <y> <z>        (mob placed at scenario start)
--   route <seconds> <x> <y> <z>      (player glides to this point over <seconds>)
--   wait_player <seconds>            (pause route until the player has joined, max seconds)
--   mark <text>                      (written to the log as an event)
--   save                             (ask the server to save, for reload checks)
--   end
local scenario = {spawns = {}, steps = {}, player_name = "tester"}

local function load_scenario()
	local text = read_file(dir .. "/scenario.txt") or ""
	for line in text:gmatch("[^\n]+") do
		local word = line:match("^(%S+)")
		if word == "player_name" then
			scenario.player_name = line:match("^%S+%s+(%S+)")
		elseif word == "spawn" then
			local e, x, y, z = line:match("^%S+%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
			table.insert(scenario.spawns, {entity = e, pos = {x = tonumber(x), y = tonumber(y), z = tonumber(z)}})
		elseif word == "route" then
			local t, x, y, z = line:match("^%S+%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
			table.insert(scenario.steps, {kind = "route", time = tonumber(t), pos = {x = tonumber(x), y = tonumber(y), z = tonumber(z)}})
		elseif word == "wait_player" then
			table.insert(scenario.steps, {kind = "wait_player", time = tonumber(line:match("^%S+%s+(%S+)")) or 60})
		elseif word == "mark" then
			table.insert(scenario.steps, {kind = "mark", text = line:match("^%S+%s+(.*)")})
		elseif word == "save" then
			table.insert(scenario.steps, {kind = "save"})
		end
	end
end

load_scenario()

-- A peaceful animal-type mob, so the test can show non-monsters are unaffected.
mobs:register_mob("stamina_test:dummy_animal", {
	type = "animal",
	passive = true,
	hp_min = 10,
	hp_max = 10,
	armor = 100,
	walk_velocity = 1,
	run_velocity = 2,
	collisionbox = {-0.4, -0.01, -0.4, 0.4, 0.9, 0.4},
	visual = "cube",
	textures = {{"default_grass.png"}, {"default_grass.png"}, {"default_grass.png"},
		{"default_grass.png"}, {"default_grass.png"}, {"default_grass.png"}},
	walk_chance = 100,
	view_range = 5,
	water_damage = 0,
	lava_damage = 0,
	light_damage = 0,
	fall_damage = 0
})

local log = nil
local elapsed = 0
local started = false
local finished = false
local step_index = 0
local step_time = 0
local move_from = nil
local move_to = nil
local move_duration = 0
local last_positions = {}
local log_timer = 0
local spawned = false

local function open_log()
	log = io.open(dir .. "/mob_log.csv", "w")
	log:write("time,id,entity,type,x,y,z,moved_speed,velocity,mob_state,stamina_state,stamina,run_velocity,base_run,attack,px,pz,event\n")
	log:flush()
end

local function player()
	return core.get_player_by_name(scenario.player_name)
end

-- Flat ground: grass at y = 0, air above, in the area used by the routes.
local function prepare_ground()
	local vm_area_min = {x = -60, y = -4, z = -60}
	local vm_area_max = {x = 200, y = 20, z = 60}
	core.load_area(vm_area_min, vm_area_max)
end

local function build_ground()
	local grass = core.get_content_id("default:dirt_with_grass")
	local air = core.get_content_id("air")
	local p1 = {x = -60, y = -4, z = -60}
	local p2 = {x = 200, y = 20, z = 60}
	local vm = core.get_voxel_manip()
	local e1, e2 = vm:read_from_map(p1, p2)
	local a = VoxelArea:new({MinEdge = e1, MaxEdge = e2})
	local data = vm:get_data()
	for z = p1.z, p2.z do
		for x = p1.x, p2.x do
			for y = p1.y, p2.y do
				local vi = a:index(x, y, z)
				if y < 0 then
					data[vi] = core.get_content_id("default:dirt")
				elseif y == 0 then
					data[vi] = grass
				else
					data[vi] = air
				end
			end
		end
	end
	vm:set_data(data)
	vm:write_to_map()
	vm:update_map()
end

local ground_ready = false
local ground_timer = 0

local function start_scenario()
	build_ground()
	for _, s in ipairs(scenario.spawns) do
		local obj = core.add_entity(s.pos, s.entity)
		if not obj then
			core.log("error", "[stamina_test] could not spawn " .. s.entity)
		else
			local ent = obj:get_luaentity()
			-- keep test monsters focused on the player
			if ent and ent.type == "monster" then ent.attack_animals = false; ent.damage = 0; ent.light_damage = 0 end
		end
	end
	spawned = true
	started = true
	core.log("action", "[stamina_test] scenario started")
end

local function begin_step()
	step_index = step_index + 1
	step_time = 0
	local step = scenario.steps[step_index]
	if not step then
		finished = true
		write_file(dir .. "/done.txt", "done\n")
		core.log("action", "[stamina_test] scenario finished")
		return
	end
	if step.kind == "route" then
		local p = player()
		move_from = p and p:get_pos() or step.pos
		move_to = step.pos
		move_duration = step.time
	elseif step.kind == "mark" then
		if log then log:write(string.format("%.2f,,,,,,,,,,,,,,,,,mark: %s\n", elapsed, step.text)) end
	elseif step.kind == "save" then
		core.save_gen_notify = nil
		-- nothing else needed: the server saves on shutdown
	end
end

local function drive_player(dtime)
	local step = scenario.steps[step_index]
	local p = player()
	if not step or not p then return end

	if step.kind == "wait_player" then
		return
	end

	if step.kind == "route" and move_to then
		local f = move_duration > 0 and math.min(step_time / move_duration, 1) or 1
		local target = {
			x = move_from.x + (move_to.x - move_from.x) * f,
			y = move_from.y + (move_to.y - move_from.y) * f,
			z = move_from.z + (move_to.z - move_from.z) * f
		}
		p:set_pos(target)
	end
end

local function step_done()
	local step = scenario.steps[step_index]
	if not step then return true end
	if step.kind == "wait_player" then
		return player() ~= nil or step_time >= step.time
	end
	if step.kind == "route" then
		return step_time >= step.time
	end
	return true
end

local function horizontal_speed(v)
	return math.sqrt(v.x * v.x + v.z * v.z)
end

local function log_mobs(dtime)
	local p = player()
	local ppos = p and p:get_pos() or {x = 0, z = 0}
	for _, obj in ipairs(core.get_objects_inside_radius({x = 60, y = 1, z = 0}, 250)) do
		local ent = obj:get_luaentity()
		if ent and ent.run_velocity and ent.walk_velocity and obj:get_pos() then
			local pos = obj:get_pos()
			local id = tostring(ent) 
			local prev = last_positions[obj]
			local moved = 0
			if prev and prev.dt > 0 then
				local dx = pos.x - prev.x
				local dz = pos.z - prev.z
				moved = math.sqrt(dx * dx + dz * dz) / prev.dt
			end
			last_positions[obj] = {x = pos.x, z = pos.z, dt = 0}
			local attacking = ""
			if ent.attack and ent.attack.is_player and ent.attack:is_player() then
				attacking = ent.attack:get_player_name()
			elseif ent.attack and ent.attack.get_luaentity and ent.attack:get_luaentity() then
				attacking = ent.attack:get_luaentity().name or "entity"
			end
			log:write(string.format(
				"%.2f,%s,%s,%s,%.2f,%.2f,%.2f,%.2f,%.2f,%s,%s,%s,%.3f,%s,%s,%.2f,%.2f,\n",
				elapsed, id, ent.name or "?", ent.type or "?", pos.x, pos.y, pos.z,
				moved, horizontal_speed(obj:get_velocity() or {x = 0, y = 0, z = 0}),
				tostring(ent.state), tostring(ent.stamina_state or ""),
				ent.stamina and string.format("%.1f", ent.stamina) or "",
				ent.run_velocity, ent.stamina_base_run and string.format("%.3f", ent.stamina_base_run) or "",
				attacking, ppos.x, ppos.z))
		end
	end
	log:flush()
end

core.register_globalstep(function(dtime)

	local tp = player()
	if tp and tp:get_hp() < 20 then tp:set_hp(20) end

	if finished then return end

	ground_timer = ground_timer + dtime

	if not ground_ready then
		if ground_timer < 1 then return end
		prepare_ground()
		ground_ready = true
		return
	end

	if not started then
		-- give the map a moment to emerge, then build the flat ground
		if ground_timer < 3 then return end
		open_log()
		start_scenario()
		begin_step()
		return
	end

	elapsed = elapsed + dtime
	step_time = step_time + dtime

	for obj, prev in pairs(last_positions) do
		prev.dt = prev.dt + dtime
	end

	drive_player(dtime)

	log_timer = log_timer + dtime
	if log_timer >= 0.2 then
		log_timer = 0
		log_mobs(dtime)
	end

	if step_done() then
		begin_step()
	end
end)

core.register_on_mods_loaded(function()
	core.log("action", "[stamina_test] loaded, scenario steps: " .. #scenario.steps)
end)

