-- Live test: a look-alike foreign mob must be left alone by the add-ons,
-- while a genuine Mobs Redo monster is still wrapped.

local world = core.get_worldpath()
local dir = world .. "/foreign_test"
local PLAYER = "tester"
local LOOKALIKE = "foreign_test:lookalike"
local REDO = "mobs_monster:tree_monster"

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
	core.log("action", "[foreign_test] " .. line)
end

local function fail(msg)
	append_result("FAIL " .. msg)
	write_file(dir .. "/done.txt", "fail\n")
end

local function pass(msg)
	append_result("PASS " .. msg)
end

-- Looks like a Mobs Redo mob to the old duck-type checks, but is not one:
-- no yaw_to_pos, and not registered through mobs:register_mob.
core.register_entity(LOOKALIKE, {
	initial_properties = {
		hp_max = 20,
		physical = true,
		collisionbox = {-0.4, 0, -0.4, 0.4, 1.8, 0.4},
		visual = "cube",
		textures = {"default_stone.png", "default_stone.png", "default_stone.png",
			"default_stone.png", "default_stone.png", "default_stone.png"}
	},
	hp_min = 20,
	type = "monster",
	walk_velocity = 1,
	run_velocity = 2,
	reach = 3,
	view_range = 16,
	state = "stand",
	health = 20,
	_timer = 0,

	set_velocity = function(self, v)
		local yaw = self.object:get_yaw() or 0
		self.object:set_velocity({
			x = math.sin(yaw) * -v,
			y = (self.object:get_velocity() or {}).y or 0,
			z = math.cos(yaw) * v
		})
	end,

	on_activate = function(self)
		self.object:set_armor_groups({fleshy = 100})
	end,

	get_staticdata = function()
		return ""
	end,

	on_step = function(self, dtime)
		self._timer = (self._timer or 0) + dtime
		local player = core.get_player_by_name(PLAYER)
		if not player then return end
		local pos = self.object:get_pos()
		local ppos = player:get_pos()
		if not pos or not ppos then return end
		self.attack = player
		self.state = "attack"
		local yaw = core.dir_to_yaw({x = ppos.x - pos.x, y = 0, z = ppos.z - pos.z})
		self.object:set_yaw(yaw)
		self:set_velocity(self.run_velocity)
	end
})

local built = false
local spawned = false
local checked = false
local join_time = nil
local look_obj = nil
local redo_obj = nil

local function build_map()
	if built then return end
	built = true
	for x = -6, 12 do
		for z = -6, 6 do
			core.set_node({x = x, y = 0, z = z}, {name = "default:stone"})
			for y = 1, 4 do
				core.set_node({x = x, y = y, z = z}, {name = "air"})
			end
		end
	end
	-- Wall so a wrapped look-alike would enter path steering.
	for z = -2, 2 do
		for y = 1, 3 do
			core.set_node({x = 3, y = y, z = z}, {name = "default:stone"})
		end
	end
end

core.register_on_mods_loaded(function()
	local look = core.registered_entities[LOOKALIKE]
	local redo = core.registered_entities[REDO]
	if not look then
		fail("look-alike entity was not registered")
		return
	end
	if look.yaw_to_pos then
		fail("look-alike unexpectedly has yaw_to_pos")
		return
	end
	if not (look.run_velocity and look.walk_velocity and look.set_velocity) then
		fail("look-alike is missing the old duck-type fields")
		return
	end
	if not redo or not redo.yaw_to_pos then
		fail("genuine Mobs Redo tree monster is missing")
		return
	end
	pass("look-alike registered without yaw_to_pos")
end)

core.register_on_joinplayer(function(player)
	build_map()
	player:set_pos({x = 8, y = 1.5, z = 0})
	join_time = 0
end)

local function cmd(name, param)
	local def = core.registered_chatcommands[name]
	if not def then return false, "missing command " .. name end
	return def.func(PLAYER, param)
end

core.register_globalstep(function(dtime)
	if join_time == nil or checked then return end
	join_time = join_time + dtime
	local player = core.get_player_by_name(PLAYER)
	if not player then return end
	player:set_hp(20)

	if not spawned and join_time > 1 then
		spawned = true
		build_map()
		player:set_pos({x = 8, y = 1.5, z = 0})
		look_obj = core.add_entity({x = 0, y = 1.5, z = 0}, LOOKALIKE)
		redo_obj = core.add_entity({x = 0, y = 1.5, z = 4}, REDO)
		if not look_obj or not redo_obj then
			fail("could not spawn test mobs")
			return
		end
		local redo = redo_obj:get_luaentity()
		if redo and redo.do_attack then
			redo:do_attack(player)
		end
	end

	if not spawned or join_time < 8 then return end
	checked = true

	local look = look_obj and look_obj:get_luaentity()
	local redo = redo_obj and redo_obj:get_luaentity()
	if not look then
		fail("look-alike disappeared")
		return
	end
	if not redo then
		fail("tree monster disappeared")
		return
	end

	if look.stamina_state or look.stamina_traits or look.stamina_base_run then
		fail("mobs_stamina took over the look-alike")
		return
	end
	pass("mobs_stamina left the look-alike alone")

	if look.pathfinding_state or look.pf_path then
		fail("mobs_pathfinding took over the look-alike")
		return
	end
	pass("mobs_pathfinding left the look-alike alone")

	if look.mobs_health_keep or look.mobs_health_custom then
		fail("mobs_health took over the look-alike")
		return
	end
	local ok, msg = cmd("mobs_health", LOOKALIKE .. " 40")
	if ok then
		fail("mobs_health accepted the look-alike species: " .. tostring(msg))
		return
	end
	pass("mobs_health rejected the look-alike species")

	if not redo.stamina_state then
		fail("mobs_stamina did not wrap the genuine Mobs Redo monster")
		return
	end
	pass("mobs_stamina still wraps genuine Mobs Redo")

	ok, msg = cmd("mobs_health", REDO .. " 40")
	if not ok then
		fail("mobs_health rejected genuine Mobs Redo: " .. tostring(msg))
		return
	end
	pass("mobs_health still accepts genuine Mobs Redo")

	append_result("foreign mob test complete")
	write_file(dir .. "/done.txt", "ok\n")
end)
