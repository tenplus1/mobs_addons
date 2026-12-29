-- stamina_test: reusable live test harness for mob behaviour.
-- Reads harness/scenario.txt from the world folder, builds an optional test
-- map, drives a real connected player, logs mob data to harness/mob_log.csv,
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

local function split_words(line)
	local words = {}
	local i = 1
	local n = #line
	while i <= n do
		while i <= n and string.sub(line, i, i) == " " do
			i = i + 1
		end
		if i > n then break end
		local j = i
		while j <= n and string.sub(line, j, j) ~= " " do
			j = j + 1
		end
		table.insert(words, string.sub(line, i, j - 1))
		i = j
	end
	return words
end

-- Scenario format, one item per line:
--   player_name <name>
--   map <name>                       (build a coded test map)
--   spawn <entity> <x> <y> <z>
--   player_pos <x> <y> <z>           (place the player once they have joined)
--   route <seconds> <x> <y> <z>
--   hold <seconds>                   (keep the player where they are)
--   wait_player <seconds>
--   mark <text>
--   save
--   wield <item>                     (player holds this item)
--   follow player                    (spawned animals follow the player)
--   attack_entity <entity>           (spawned monsters attack this entity)
--   stop_on_goal <kind>              (end a hold shortly after the goal is reached)
--   detect                           (do not force monsters to attack; they must notice)
--   keep_damage                      (leave monster damage on and log player health)
local scenario = {
	spawns = {}, steps = {}, player_name = "tester", map = "flat",
	follow_player = false, attack_entity = nil, wield = nil,
	detect = false, keep_damage = false, stop_on_goal = nil
}

local function load_scenario()
	local text = read_file(dir .. "/scenario.txt") or ""
	local start = 1
	while start <= #text do
		local nl = string.find(text, "\n", start, true)
		local line
		if nl then
			line = string.sub(text, start, nl - 1)
			start = nl + 1
		else
			line = string.sub(text, start)
			start = #text + 1
		end
		if string.sub(line, -1) == "\r" then
			line = string.sub(line, 1, -2)
		end
		local words = split_words(line)
		local word = words[1]
		if word == "player_name" then
			scenario.player_name = words[2] or scenario.player_name
		elseif word == "map" then
			scenario.map = words[2] or "flat"
		elseif word == "spawn" then
			table.insert(scenario.spawns, {
				entity = words[2],
				pos = {x = tonumber(words[3]), y = tonumber(words[4]), z = tonumber(words[5])}
			})
		elseif word == "player_pos" then
			scenario.player_pos = {x = tonumber(words[2]), y = tonumber(words[3]), z = tonumber(words[4])}
		elseif word == "route" then
			table.insert(scenario.steps, {
				kind = "route",
				time = tonumber(words[2]),
				pos = {x = tonumber(words[3]), y = tonumber(words[4]), z = tonumber(words[5])}
			})
		elseif word == "hold" then
			table.insert(scenario.steps, {kind = "hold", time = tonumber(words[2]) or 1})
		elseif word == "wait_player" then
			table.insert(scenario.steps, {kind = "wait_player", time = tonumber(words[2]) or 60})
		elseif word == "mark" then
			table.insert(scenario.steps, {kind = "mark", text = string.sub(line, 6)})
		elseif word == "save" then
			table.insert(scenario.steps, {kind = "save"})
		elseif word == "wield" then
			scenario.wield = words[2]
		elseif word == "follow" then
			scenario.follow_player = (words[2] == "player")
		elseif word == "attack_entity" then
			scenario.attack_entity = words[2]
		elseif word == "detect" then
			scenario.detect = true
		elseif word == "keep_damage" then
			scenario.keep_damage = true
		elseif word == "stop_on_goal" then
			scenario.stop_on_goal = words[2] or "player"
		end
	end
end

load_scenario()

-- Walkable glass whose collision sits in the upper half of the node, so a
-- low chase ray can miss it while the stock melee ray still hits it.
core.register_node("stamina_test:high_glass", {
	description = "High Glass",
	drawtype = "nodebox",
	tiles = {"default_glass.png"},
	use_texture_alpha = "clip",
	paramtype = "light",
	sunlight_propagates = true,
	walkable = true,
	groups = {cracky = 3, oddly_breakable_by_hand = 3},
	node_box = {
		type = "fixed",
		fixed = {-0.5, 0.0, -0.5, 0.5, 0.5, 0.5}
	},
	collision_box = {
		type = "fixed",
		fixed = {-0.5, 0.0, -0.5, 0.5, 0.5, 0.5}
	},
	selection_box = {
		type = "fixed",
		fixed = {-0.5, 0.0, -0.5, 0.5, 0.5, 0.5}
	}
})

-- A 0.4-wide slit, narrower than the tree monster collision box.
core.register_node("stamina_test:narrow_slit", {
	description = "Narrow Slit",
	drawtype = "nodebox",
	tiles = {"default_stone.png"},
	paramtype = "light",
	groups = {cracky = 3},
	node_box = {
		type = "fixed",
		fixed = {
			{-0.5, -0.5, -0.5, -0.2, 0.5, 0.5},
			{0.2, -0.5, -0.5, 0.5, 0.5, 0.5}
		}
	},
	collision_box = {
		type = "fixed",
		fixed = {
			{-0.5, -0.5, -0.5, -0.2, 0.5, 0.5},
			{0.2, -0.5, -0.5, 0.5, 0.5, 0.5}
		}
	}
})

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

mobs:register_mob("stamina_test:follow_animal", {
	type = "animal",
	passive = true,
	hp_min = 20,
	hp_max = 20,
	armor = 100,
	walk_velocity = 2,
	run_velocity = 3,
	reach = 3,
	collisionbox = {-0.35, -0.01, -0.35, 0.35, 0.9, 0.35},
	visual = "cube",
	textures = {{"default_grass.png"}, {"default_grass.png"}, {"default_grass.png"},
		{"default_grass.png"}, {"default_grass.png"}, {"default_grass.png"}},
	walk_chance = 100,
	view_range = 24,
	follow = "default:apple",
	water_damage = 0,
	lava_damage = 0,
	light_damage = 0,
	fall_damage = 0,
	fear_height = 3
})

mobs:register_mob("stamina_test:explode_monster", {
	type = "monster",
	passive = false,
	hp_min = 20,
	hp_max = 20,
	armor = 100,
	reach = 3,
	attack_type = "explode",
	explosion_radius = 2,
	explosion_timer = 3,
	damage = 10,
	view_range = 15,
	collisionbox = {-0.3, -0.01, -0.3, 0.3, 0.9, 0.3},
	visual = "cube",
	textures = {{"default_obsidian.png"}, {"default_obsidian.png"}, {"default_obsidian.png"},
		{"default_obsidian.png"}, {"default_obsidian.png"}, {"default_obsidian.png"}},
	walk_velocity = 1,
	run_velocity = 2,
	walk_chance = 0,
	water_damage = 0,
	lava_damage = 0,
	light_damage = 0,
	fall_damage = 0
})

-- Foreign mob shaped like VoxeLibre mcl_mobs: do_states takes a second
-- argument, line_of_sight exists, and there is no stop_attack.
core.register_entity("stamina_test:foreign_mob", {
	initial_properties = {
		physical = true,
		collide_with_objects = true,
		collisionbox = {-0.3, 0.0, -0.3, 0.3, 0.9, 0.3},
		visual = "cube",
		textures = {"default_clay.png", "default_clay.png", "default_clay.png",
			"default_clay.png", "default_clay.png", "default_clay.png"}
	},
	run_velocity = 1,
	walk_velocity = 1,
	_foreign_steps = 0,
	set_velocity = function(self, v)
		self.object:set_velocity({x = 0, y = 0, z = 0})
	end,
	line_of_sight = function(self, pos1, pos2, stepsize)
		return true
	end,
	do_states = function(self, dtime, player_in_active_range)
		if player_in_active_range == nil then
			error("foreign do_states missing second argument")
		end
		self._foreign_steps = (self._foreign_steps or 0) + 1
	end,
	on_step = function(self, dtime)
		self:do_states(dtime, true)
	end,
	get_staticdata = function()
		return ""
	end
})

mobs:register_mob("stamina_test:flee_animal", {
	type = "animal",
	passive = true,
	hp_min = 20,
	hp_max = 20,
	armor = 100,
	walk_velocity = 2,
	run_velocity = 3,
	collisionbox = {-0.35, -0.01, -0.35, 0.35, 0.9, 0.35},
	visual = "cube",
	textures = {{"default_grass.png"}, {"default_grass.png"}, {"default_grass.png"},
		{"default_grass.png"}, {"default_grass.png"}, {"default_grass.png"}},
	walk_chance = 0,
	view_range = 16,
	runaway_from = {"player"},
	water_damage = 0,
	lava_damage = 0,
	light_damage = 0,
	fall_damage = 0
})

mobs:register_mob("stamina_test:stand_animal", {
	type = "animal",
	passive = true,
	hp_min = 40,
	hp_max = 40,
	armor = 100,
	walk_velocity = 1,
	run_velocity = 1,
	collisionbox = {-0.4, -0.01, -0.4, 0.4, 0.9, 0.4},
	visual = "cube",
	textures = {{"default_dirt.png"}, {"default_dirt.png"}, {"default_dirt.png"},
		{"default_dirt.png"}, {"default_dirt.png"}, {"default_dirt.png"}},
	walk_chance = 0,
	view_range = 4,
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
local player_placed = false
local door_watch = nil
local goal_seen_at = nil
local door_opened = false
local door_toggled = false
local door_left_a = false
local door_slammed = false

local function open_log()
	log = io.open(dir .. "/mob_log.csv", "w")
	log:write("time,id,entity,type,x,y,z,moved_speed,velocity,mob_state,stamina_state,stamina,run_velocity,base_run,attack,px,py,pz,pathing,door_node,door_open,php,event\n")
	log:flush()
end

local function player()
	return core.get_player_by_name(scenario.player_name)
end

local function prepare_ground()
	core.load_area({x = -60, y = -4, z = -60}, {x = 200, y = 24, z = 60})
end

local place_map_doors
local door_is_open_at

local function set_node(data, a, x, y, z, cid)
	data[a:index(x, y, z)] = cid
end

local function fill_box(data, a, x1, y1, z1, x2, y2, z2, cid)
	local x, y, z
	for z = z1, z2 do
		for y = y1, y2 do
			for x = x1, x2 do
				set_node(data, a, x, y, z, cid)
			end
		end
	end
end

-- Full-block staircase rising toward +x or -x, 5 blocks tall, 3 wide.
local function build_full_stairs(data, a, stone, dir)
	local i, y, x, z
	for i = 1, 5 do
		if dir > 0 then
			x = 9 + i
		else
			x = -9 - i
		end
		for y = 1, i do
			for z = -2, 2 do
				set_node(data, a, x, y, z, stone)
			end
		end
	end
	if dir > 0 then
		fill_box(data, a, 15, 5, -2, 18, 5, 2, stone)
	else
		fill_box(data, a, -18, 5, -2, -15, 5, 2, stone)
	end
end

-- Stair-node staircase, 5 nodes tall, 3 wide. Each stair sits on filler stone.
-- facedir 1 raises toward +x, facedir 3 raises toward -x.
local function build_node_stairs(data, a, stone, stair, dir)
	local i, y, x, z
	for i = 1, 5 do
		if dir > 0 then
			x = 9 + i
		else
			x = -9 - i
		end
		for y = 1, i - 1 do
			for z = -2, 2 do
				set_node(data, a, x, y, z, stone)
			end
		end
		for z = -2, 2 do
			set_node(data, a, x, i, z, stair)
		end
	end
	if dir > 0 then
		fill_box(data, a, 15, 5, -2, 18, 5, 2, stone)
	else
		fill_box(data, a, -18, 5, -2, -15, 5, 2, stone)
	end
end

local function apply_stair_facedir(vm, a, dir)
	local param2 = vm:get_param2_data()
	local i, x, z
	local facedir = dir > 0 and 1 or 3
	for i = 1, 5 do
		if dir > 0 then
			x = 9 + i
		else
			x = -9 - i
		end
		for z = -2, 2 do
			param2[a:index(x, i, z)] = facedir
		end
	end
	vm:set_param2_data(param2)
end

local function build_map(name)
	local p1 = {x = -60, y = -4, z = -60}
	local p2 = {x = 200, y = 24, z = 60}
	local vm = core.get_voxel_manip()
	local e1, e2 = vm:read_from_map(p1, p2)
	local a = VoxelArea:new({MinEdge = e1, MaxEdge = e2})
	local data = vm:get_data()
	local grass = core.get_content_id("default:dirt_with_grass")
	local dirt = core.get_content_id("default:dirt")
	local air = core.get_content_id("air")
	local stone = core.get_content_id("default:stone")
	local glass = core.get_content_id("default:glass")
	local pane_name = core.registered_nodes["xpanes:pane_flat"] and "xpanes:pane_flat" or "default:glass"
	local pane = core.get_content_id(pane_name)
	local high_glass = core.get_content_id("stamina_test:high_glass")
	local slab = core.get_content_id("stairs:slab_stone")
	local stair = core.get_content_id("stairs:stair_stone")
	local snow = core.get_content_id("default:snow")
	local grass_plant = core.get_content_id("default:grass_5")
	local shrub = core.get_content_id("default:dry_shrub")
	local fern = core.get_content_id("default:fern_1")
	local slit = core.get_content_id("stamina_test:narrow_slit")
	local x, y, z

	for z = p1.z, p2.z do
		for x = p1.x, p2.x do
			for y = p1.y, p2.y do
				local vi = a:index(x, y, z)
				if y < 0 then
					data[vi] = dirt
				elseif y == 0 then
					data[vi] = grass
				else
					data[vi] = air
				end
			end
		end
	end

	if name == "stairs_full" then
		build_full_stairs(data, a, stone, 1)
	elseif name == "stairs_full_neg" then
		build_full_stairs(data, a, stone, -1)
	elseif name == "stairs_node" then
		build_node_stairs(data, a, stone, stair, 1)
	elseif name == "stairs_node_neg" then
		build_node_stairs(data, a, stone, stair, -1)
	elseif name == "far_stairs" then
		-- Platform with stairs only on the west side. Monster starts on the east.
		fill_box(data, a, -2, 1, -2, 2, 5, 2, stone)
		local i
		for i = 1, 5 do
			x = -2 - i
			for y = 1, 5 - i do
				for z = -2, 2 do
					set_node(data, a, x, y, z, stone)
				end
			end
		end
	elseif name == "wall" then
		fill_box(data, a, 4, 1, -6, 4, 3, 4, stone)
	elseif name == "opening" then
		fill_box(data, a, 4, 1, -8, 4, 3, 8, stone)
		-- 2-block-tall, 1-block-wide hole offset to +z.
		set_node(data, a, 4, 1, 3, air)
		set_node(data, a, 4, 2, 3, air)
	elseif name == "glass_wall" or name == "sight_glass" then
		fill_box(data, a, 4, 1, -3, 4, 3, 3, glass)
	elseif name == "sight_stone" then
		fill_box(data, a, 4, 1, -3, 4, 3, 3, stone)
	elseif name == "sight_glass_reach" then
		fill_box(data, a, 1, 1, -4, 1, 3, 4, glass)
	elseif name == "sight_pane_reach" then
		fill_box(data, a, 1, 1, -4, 1, 3, 4, pane)
	elseif name == "sight_sealed" then
		-- Player stands inside a closed glass box with no way in.
		fill_box(data, a, 7, 1, -1, 9, 3, 1, glass)
		fill_box(data, a, 8, 1, 0, 8, 2, 0, air)
	elseif name == "sight_sill" then
		-- Half-height stone sill with glass only in the upper half of the
		-- node above. The low chase ray can clear the sill while the stock
		-- melee ray still hits the glass.
		fill_box(data, a, 1, 1, -6, 1, 1, 6, slab)
		fill_box(data, a, 1, 2, -6, 1, 2, 6, high_glass)
	elseif name == "pillar" then
		fill_box(data, a, 0, 1, 0, 0, 12, 0, stone)
	elseif name == "decor" then
		-- Snow and non-colliding plants across the straight chase route.
		for z = 1, 7 do
			for x = -2, 2 do
				if (x + z) % 3 == 0 then
					set_node(data, a, x, 1, z, snow)
				elseif (x + z) % 3 == 1 then
					set_node(data, a, x, 1, z, grass_plant)
				else
					set_node(data, a, x, 1, z, shrub)
				end
			end
		end
		set_node(data, a, 0, 1, 4, fern)
	elseif name == "narrow_gap" then
		fill_box(data, a, 4, 1, -8, 4, 3, 8, stone)
		-- Direct slit is too narrow for the tree monster.
		set_node(data, a, 4, 1, 0, slit)
		set_node(data, a, 4, 2, 0, slit)
		-- Wider opening offset to the side.
		set_node(data, a, 4, 1, 5, air)
		set_node(data, a, 4, 2, 5, air)
	elseif name == "door_closed" or name == "door_disabled" or name == "door_locked"
	or name == "door_too_small" or name == "door_rotated_closed"
	or name == "door_rotated_open" or name == "door_open" then
		-- Sealed room: the doorway at x=4, z=0 is the only way to the player.
		fill_box(data, a, 4, 1, -6, 4, 3, 6, stone)
		fill_box(data, a, -2, 1, -6, 10, 3, -6, stone)
		fill_box(data, a, -2, 1, 6, 10, 3, 6, stone)
		fill_box(data, a, 10, 1, -6, 10, 3, 6, stone)
		set_node(data, a, 4, 1, 0, air)
		-- A normal doorway is two nodes tall. The too-small map keeps a
		-- stone lintel at y=2 so the opening is shorter than the tree monster.
		if name ~= "door_too_small" then
			set_node(data, a, 4, 2, 0, air)
		end
	elseif name == "door_and_stairs" then
		-- Sealed room with a doorway, then stairs up to a platform.
		fill_box(data, a, 4, 1, -6, 4, 3, 6, stone)
		fill_box(data, a, -2, 1, -6, 16, 3, -6, stone)
		fill_box(data, a, -2, 1, 6, 16, 3, 6, stone)
		fill_box(data, a, 16, 1, -6, 16, 8, 6, stone)
		set_node(data, a, 4, 1, 0, air)
		set_node(data, a, 4, 2, 0, air)
		local i
		for i = 1, 5 do
			x = 6 + i
			for y = 1, i do
				for z = -2, 2 do
					set_node(data, a, x, y, z, stone)
				end
			end
		end
		fill_box(data, a, 12, 5, -2, 15, 5, 2, stone)
	elseif name == "opening_offcenter" then
		fill_box(data, a, 4, 1, -8, 4, 3, 8, stone)
		set_node(data, a, 4, 1, 3, air)
		set_node(data, a, 4, 2, 3, air)
	end

	vm:set_data(data)
	if name == "stairs_node" then
		apply_stair_facedir(vm, a, 1)
	elseif name == "stairs_node_neg" then
		apply_stair_facedir(vm, a, -1)
	end
	vm:write_to_map()
	vm:update_map()
	place_map_doors(name)
end

door_is_open_at = function(pos)
	if doors and doors.get then
		local door = doors.get(pos)
		if door and door.state then
			return door:state() and true or false
		end
	end
	local node = core.get_node(pos)
	local tail = string.sub(node.name, -2)
	return tail == "_c" or tail == "_d"
end

place_map_doors = function(name)
	door_watch = nil
	if name ~= "door_closed" and name ~= "door_disabled" and name ~= "door_locked"
	and name ~= "door_too_small" and name ~= "door_rotated_closed"
	and name ~= "door_rotated_open" and name ~= "door_and_stairs"
	and name ~= "door_open" then
		return
	end
	local pos = {x = 4, y = 1, z = 0}
	local door_name = "doors:door_wood_a"
	local param2 = 1
	local state = 0
	if name == "door_locked" then
		door_name = "doors:door_steel_a"
	elseif name == "door_rotated_closed" or name == "door_and_stairs" then
		-- Rotated 90 degrees: _c is physically closed across the doorway.
		door_name = "doors:door_wood_c"
		param2 = 1
		state = 1
	elseif name == "door_rotated_open" then
		-- Rotated 90 degrees: _a is physically open, flush against the jamb.
		door_name = "doors:door_wood_a"
		param2 = 2
		state = 0
	end
	core.set_node(pos, {name = door_name, param2 = param2})
	if name ~= "door_too_small" then
		core.set_node({x = 4, y = 2, z = 0}, {name = "doors:hidden", param2 = param2})
	end
	local meta = core.get_meta(pos)
	meta:set_int("state", state)
	if name == "door_locked" then
		meta:set_string("owner", "locker")
	end
	if name == "door_open" and doors and doors.door_toggle then
		-- Toggle the same closed wooden door used by door_closed so the
		-- doorway is physically open, not merely renamed.
		doors.door_toggle(pos, core.get_node(pos), nil)
	end
	door_watch = pos
end

local function keep_player_alive(p)
	if not p then return end
	if scenario.keep_damage then
		if p:get_hp() < 8 then p:set_hp(20) end
		return
	end
	if p:get_hp() < 20 then p:set_hp(20) end
	p:set_armor_groups({immortal = 1})
end

local function wield_if_needed(p)
	if not p or not scenario.wield then return end
	local stack = p:get_wielded_item()
	if stack:get_name() ~= scenario.wield then
		p:set_wielded_item(scenario.wield)
	end
end

local function find_entity(name)
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 2, z = 0}, 80)) do
		local ent = obj:get_luaentity()
		if ent and ent.name == name then
			return obj
		end
	end
	return nil
end

local function start_follow()
	local p = player()
	if not p or not scenario.follow_player then return end
	wield_if_needed(p)
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 2, z = 0}, 80)) do
		local ent = obj:get_luaentity()
		if ent and ent.type == "animal" then
			ent.following = p
		end
	end
end

local function start_monster_chase()
	local p = player()
	if not p then return end
	if scenario.attack_entity then
		local target = find_entity(scenario.attack_entity)
		if not target then return end
		for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 2, z = 0}, 80)) do
			local ent = obj:get_luaentity()
			if ent and ent.type == "monster" and ent.do_attack then
				ent.attack_animals = true
				ent:do_attack(target, true)
			end
		end
		return
	end
	if scenario.follow_player or scenario.detect then return end
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 2, z = 0}, 80)) do
		local ent = obj:get_luaentity()
		if ent and ent.type == "monster" and ent.do_attack then
			ent:do_attack(p)
		end
	end
end

local function place_player_if_needed()
	local p = player()
	if not p then return end
	keep_player_alive(p)
	wield_if_needed(p)
	if player_placed then
		start_follow()
		if not scenario.follow_player then
			start_monster_chase()
		end
		return
	end
	local dest = scenario.player_pos or {x = 0, y = 1.5, z = 0}
	p:set_pos(dest)
	player_placed = true
	start_follow()
	start_monster_chase()
end

local ground_ready = false
local ground_timer = 0

local function start_scenario()
	build_map(scenario.map or "flat")
	for _, s in ipairs(scenario.spawns) do
		local obj = core.add_entity(s.pos, s.entity)
		if not obj then
			core.log("error", "[stamina_test] could not spawn " .. tostring(s.entity))
		else
			local ent = obj:get_luaentity()
			if ent and ent.type == "monster" then
				ent.attack_animals = scenario.attack_entity and true or false
				if not scenario.keep_damage then
					ent.damage = 0
				end
				ent.light_damage = 0
			end
			if ent and ent.name == "stamina_test:stand_animal" then
				ent.order = "stand"
			end
		end
	end
	spawned = true
	started = true
	core.log("action", "[stamina_test] scenario started map=" .. tostring(scenario.map))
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
	elseif step.kind == "hold" then
		local p = player()
		move_from = p and p:get_pos() or scenario.player_pos
		move_to = move_from
		move_duration = step.time
	elseif step.kind == "mark" then
		if log then
			log:write(string.format("%.2f,,,,,,,,,,,,,,,,,,,,,,mark: %s\n", elapsed, step.text))
		end
	end
end

local function drive_player(dtime)
	local step = scenario.steps[step_index]
	local p = player()
	if not step or not p then return end
	keep_player_alive(p)
	wield_if_needed(p)

	if step.kind == "wait_player" then
		return
	end

	if (step.kind == "route" or step.kind == "hold") and move_to then
		local f = 1
		if step.kind == "route" then
			f = move_duration > 0 and math.min(step_time / move_duration, 1) or 1
		end
		p:set_pos({
			x = move_from.x + (move_to.x - move_from.x) * f,
			y = move_from.y + (move_to.y - move_from.y) * f,
			z = move_from.z + (move_to.z - move_from.z) * f
		})
	end
end

local function step_done()
	local step = scenario.steps[step_index]
	if not step then return true end
	if step.kind == "wait_player" then
		return player() ~= nil or step_time >= step.time
	end
	if step.kind == "route" or step.kind == "hold" then
		return step_time >= step.time
	end
	return true
end

local function horizontal_speed(v)
	return math.sqrt(v.x * v.x + v.z * v.z)
end

local function xz_dist(ax, az, bx, bz)
	local dx = ax - bx
	local dz = az - bz
	return math.sqrt(dx * dx + dz * dz)
end

local function note_door()
	if not door_watch then return end
	local node = core.get_node(door_watch)
	local tail = string.sub(node.name, -2)
	if door_is_open_at(door_watch) then door_opened = true end
	if tail == "_a" or tail == "_b" then door_toggled = true end
	if node.name ~= "doors:door_wood_a" then door_left_a = true end
	if tail == "_c" or tail == "_d" then door_slammed = true end
end

local function tree_near_player(max_dist, max_dy)
	local p = player()
	local obj = find_entity("mobs_monster:tree_monster")
	if not p or not obj then return false, nil end
	local pos = obj:get_pos()
	local pp = p:get_pos()
	if not pos or not pp then return false, nil end
	if xz_dist(pos.x, pos.z, pp.x, pp.z) > max_dist then return false, pos end
	if math.abs(pp.y - (pos.y - 1.0)) > max_dy then return false, pos end
	return true, pos
end

local function goal_reached()
	local kind = scenario.stop_on_goal
	if not kind then return false end
	note_door()
	if kind == "player" then
		return tree_near_player(2.8, 1.8)
	end
	if kind == "flat" then
		local p = player()
		local obj = find_entity("mobs_monster:tree_monster")
		if not p or not obj then return false end
		local pos = obj:get_pos()
		local pp = p:get_pos()
		if not pos or not pp then return false end
		return xz_dist(pos.x, pos.z, pp.x, pp.z) <= 2.4
	end
	if kind == "platform" then
		local near, pos = tree_near_player(3.2, 8)
		return near and pos and pos.y >= 6.2
	end
	if kind == "door_closed" then
		local near, pos = tree_near_player(2.8, 1.8)
		return near and pos and pos.x >= 4.6 and door_opened
	end
	if kind == "door_rotated_closed" then
		local near, pos = tree_near_player(2.8, 1.8)
		return near and pos and pos.x >= 4.6 and door_toggled
	end
	if kind == "door_rotated_open" then
		local near, pos = tree_near_player(2.8, 1.8)
		return near and pos and pos.x >= 4.6 and (not door_left_a) and (not door_slammed)
	end
	if kind == "door_and_stairs" then
		local near, pos = tree_near_player(3.2, 1.8)
		return near and pos and pos.y >= 6.2 and door_toggled
	end
	if kind == "prey" then
		local mob = find_entity("mobs_monster:tree_monster")
		local prey = find_entity("stamina_test:stand_animal")
		if not mob or not prey then return false end
		local pos = mob:get_pos()
		local other = prey:get_pos()
		if not pos or not other then return false end
		if pos.x < 4.6 then return false end
		if xz_dist(pos.x, pos.z, other.x, other.z) > 2.8 then return false end
		return math.abs(other.y - (pos.y - 1.0)) <= 1.8
	end
	return false
end

local function log_mobs(dtime)
	local p = player()
	local ppos = p and p:get_pos() or {x = 0, y = 0, z = 0}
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
			local pathing = ""
			if ent.pathfinding_state then pathing = ent.pathfinding_state end
			local door_node = ""
			local door_open = ""
			if door_watch then
				door_node = core.get_node(door_watch).name
				door_open = door_is_open_at(door_watch) and "1" or "0"
			end
			local php = p and p:get_hp() or 0
			log:write(string.format(
				"%.2f,%s,%s,%s,%.2f,%.2f,%.2f,%.2f,%.2f,%s,%s,%s,%.3f,%s,%s,%.2f,%.2f,%.2f,%s,%s,%s,%s,\n",
				elapsed, id, ent.name or "?", ent.type or "?", pos.x, pos.y, pos.z,
				moved, horizontal_speed(obj:get_velocity() or {x = 0, y = 0, z = 0}),
				tostring(ent.state), tostring(ent.stamina_state or ""),
				ent.stamina and string.format("%.1f", ent.stamina) or "",
				ent.run_velocity, ent.stamina_base_run and string.format("%.3f", ent.stamina_base_run) or "",
				attacking, ppos.x, ppos.y, ppos.z, pathing, door_node, door_open, php))
		end
	end
	log:flush()
end

core.register_on_joinplayer(function(p)
	keep_player_alive(p)
	-- Keep the joining player above the ground so a late map build cannot
	-- drop them into the void or onto unfinished terrain.
	p:set_pos({x = 0, y = 2.5, z = 0})
end)

core.register_globalstep(function(dtime)

	local tp = player()
	if tp then
		keep_player_alive(tp)
		wield_if_needed(tp)
	end

	if finished then return end

	ground_timer = ground_timer + dtime

	if not ground_ready then
		if ground_timer < 1 then return end
		prepare_ground()
		ground_ready = true
		return
	end

	if not started then
		if ground_timer < 3 then return end
		open_log()
		start_scenario()
		-- Mapgen can still decorate a late chunk, so build the test map again.
		build_map(scenario.map or "flat")
		place_player_if_needed()
		begin_step()
		return
	end

	place_player_if_needed()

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

	if scenario.stop_on_goal then
		if goal_reached() then
			if not goal_seen_at then
				goal_seen_at = elapsed
			elseif elapsed >= goal_seen_at + 1.5 then
				finished = true
				write_file(dir .. "/done.txt", "done\n")
				core.log("action", "[stamina_test] scenario finished early")
				return
			end
		end
	end

	if step_done() then
		begin_step()
	end
end)

core.register_on_mods_loaded(function()
	core.log("action", "[stamina_test] loaded, scenario steps: " .. #scenario.steps
		.. " map=" .. tostring(scenario.map))
end)
