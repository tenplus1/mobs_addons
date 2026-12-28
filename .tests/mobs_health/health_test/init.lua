-- Live test for mobs_health. Writes health_test/results.txt and health_test/done.txt.

local world = core.get_worldpath()
local dir = world .. "/health_test"
local SPECIES = "mobs_monster:tree_monster"
local PLAYER = "tester"
local OVERRIDE = 80
local CUSTOM = 200
local DAMAGE = 25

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
	core.log("action", "[health_test] " .. line)
end

local function fail(msg)
	append_result("FAIL " .. msg)
	write_file(dir .. "/done.txt", "fail\n")
end

local function pass(msg)
	append_result("PASS " .. msg)
end

local function phase()
	local text = read_file(dir .. "/phase.txt") or "1"
	if text:sub(1, 1) == "2" then return 2 end
	return 1
end

local function cmd(name, param)
	local def = core.registered_chatcommands[name]
	if not def then return false, "missing command " .. name end
	return def.func(PLAYER, param)
end

local function mob_info(ent)
	if not ent or not ent.object then return nil end
	local prop = ent.object:get_properties()
	return {
		name = ent.name,
		health = ent.health,
		hp_max = prop and prop.hp_max,
		prop_hp_max = ent.prop and ent.prop.hp_max,
		infotext = prop and prop.infotext or "",
		custom = ent.mobs_health_custom and true or false
	}
end

local function find_mobs(pred)
	local found = {}
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 8, z = 0}, 40)) do
		local ent = obj:get_luaentity()
		if ent and ent.name == SPECIES and pred(ent) then
			found[#found + 1] = ent
		end
	end
	return found
end

local function first_mob(pred)
	local list = find_mobs(pred)
	return list[1]
end

local function is_custom_mob(ent)
	return ent.mobs_health_custom and true or false
end

local function damage_mob(ent, amount)
	ent.health = ent.health - amount
	ent:check_for_death({type = "punch"})
end

local function protect_from_light(ent)
	if ent then
		ent.light_damage = 0
	end
end

local function protect_loaded_mobs()
	for _, obj in ipairs(core.get_objects_inside_radius({x = 0, y = 8, z = 0}, 40)) do
		local ent = obj:get_luaentity()
		if ent and ent.name == SPECIES then
			protect_from_light(ent)
		end
	end
end

local function infotext_has_max(ent, max_hp)
	local info = mob_info(ent)
	if not info then return false end
	local needle = " / " .. tostring(max_hp)
	return info.infotext:find(needle, 1, true) ~= nil
end

local started = false
local finished = false
local wait = 0
local ready_at = nil
local prepared = false

local function prepare_world()
	if prepared then return end
	core.forceload_block({x = 0, y = 8, z = 0}, true)
	prepared = true
end

local function ensure_player()
	local player = core.get_player_by_name(PLAYER)
	if not player then return false end
	local privs = core.get_player_privs(PLAYER)
	privs.server = true
	privs.fly = true
	privs.noclip = true
	core.set_player_privs(PLAYER, privs)
	player:set_pos({x = 0, y = 8.5, z = 0})
	player:set_hp(20)
	return true
end

local function run_phase1()

	local ok, msg

	ok, msg = cmd("mobs_health", "")
	if not ok or not msg or msg:find("Usage:", 1, true) == nil then
		fail("empty /mobs_health should show usage, got: " .. tostring(msg))
		return
	end
	pass("empty command shows usage")

	ok, msg = cmd("mobs_health", "not_a_mob 10")
	if ok or not msg or msg:find("Unknown", 1, true) == nil then
		fail("unknown species should error, got: " .. tostring(msg))
		return
	end
	pass("unknown species is rejected")

	ok, msg = cmd("mobs_health", SPECIES .. " 0")
	if ok or not msg or msg:find("whole number", 1, true) == nil then
		fail("health 0 should error, got: " .. tostring(msg))
		return
	end
	pass("invalid health is rejected")

	ok, msg = cmd("mobs_health_spawn", SPECIES)
	if ok or not msg or msg:find("Usage:", 1, true) == nil then
		fail("spawn usage error missing, got: " .. tostring(msg))
		return
	end
	pass("spawn command shows usage errors")

	ok, msg = cmd("mobs_health", SPECIES .. " " .. OVERRIDE)
	if not ok then
		fail("could not set override: " .. tostring(msg))
		return
	end
	pass("set species override to " .. OVERRIDE)

	ok, msg = cmd("mobs_health", "list")
	if not ok or not msg or msg:find(SPECIES .. " = " .. OVERRIDE, 1, true) == nil then
		fail("list did not show override, got: " .. tostring(msg))
		return
	end
	pass("list shows the override")

	local obj = core.add_entity({x = 3, y = 8.5, z = 0}, SPECIES)
	local spawned = obj and obj:get_luaentity()
	protect_from_light(spawned)
	local info = mob_info(spawned)
	if not info or info.health ~= OVERRIDE or info.hp_max ~= OVERRIDE or info.prop_hp_max ~= OVERRIDE then
		fail("new spawn did not get override health: " .. dump(info))
		return
	end
	if not infotext_has_max(spawned, OVERRIDE) then
		fail("nametag/infotext did not show override max: " .. tostring(info.infotext))
		return
	end
	pass("newly spawned mob has override health " .. OVERRIDE)

	ok, msg = cmd("mobs_health_spawn", SPECIES .. " " .. CUSTOM)
	if not ok then
		fail("custom spawn failed: " .. tostring(msg))
		return
	end

	local custom = first_mob(is_custom_mob)
	protect_from_light(custom)
	info = mob_info(custom)
	if not info or info.health ~= CUSTOM or info.hp_max ~= CUSTOM or info.prop_hp_max ~= CUSTOM then
		fail("custom spawn health wrong: " .. dump(info))
		return
	end
	if not infotext_has_max(custom, CUSTOM) then
		fail("custom spawn infotext missing max: " .. tostring(info.infotext))
		return
	end
	pass("custom-spawned mob has health " .. CUSTOM)

	damage_mob(custom, DAMAGE)
	info = mob_info(custom)
	local expect = CUSTOM - DAMAGE
	if not info or info.health ~= expect then
		fail("damage did not reduce custom health normally: " .. dump(info))
		return
	end
	if info.hp_max ~= CUSTOM or info.health == 40 then
		fail("custom health was clamped to stock maximum: " .. dump(info))
		return
	end
	pass("damage reduced custom health to " .. expect .. " without clamping to stock max")

	local pos = custom.object:get_pos()
	write_file(dir .. "/custom_pos.txt", core.serialize(pos))
	write_file(dir .. "/custom_health.txt", tostring(info.health))
	write_file(dir .. "/phase.txt", "2\n")
	pass("phase 1 complete")
	write_file(dir .. "/done.txt", "phase1\n")
end

-- Record the health that is actually saved when the server stops.
local function save_custom_health_on_shutdown()
	-- Only snapshot after phase 1, so the reload check sees the saved value.
	local done = read_file(dir .. "/done.txt") or ""
	if done:sub(1, 6) ~= "phase1" then return end
	local custom = first_mob(is_custom_mob)
	if custom and custom.health then
		write_file(dir .. "/custom_health.txt", tostring(custom.health))
	end
end

local function run_phase2()

	local custom = first_mob(is_custom_mob)
	if not custom then
		local saved_pos = core.deserialize(read_file(dir .. "/custom_pos.txt") or "")
		if saved_pos then
			for _, obj in ipairs(core.get_objects_inside_radius(saved_pos, 20)) do
				local ent = obj:get_luaentity()
				if ent and ent.name == SPECIES then
					local prop = ent.object:get_properties()
					if prop and prop.hp_max == CUSTOM then
						custom = ent
						break
					end
				end
			end
		end
	end
	protect_from_light(custom)
	local info = mob_info(custom)
	local saved_health = tonumber(read_file(dir .. "/custom_health.txt") or "")
	if not info or info.hp_max ~= CUSTOM or info.prop_hp_max ~= CUSTOM then
		fail("custom max did not survive reload: " .. dump(info))
		return
	end
	if not saved_health or info.health ~= saved_health then
		fail("custom health did not survive reload: " .. dump(info)
			.. " saved " .. tostring(saved_health)
			.. " light_damage " .. tostring(custom and custom.light_damage))
		return
	end
	if not infotext_has_max(custom, CUSTOM) then
		fail("reloaded custom infotext missing max: " .. tostring(info.infotext))
		return
	end
	pass("custom-spawned mob kept health " .. info.health .. " / " .. CUSTOM .. " after reload")

	damage_mob(custom, 10)
	info = mob_info(custom)
	if not info or info.health ~= saved_health - 10 or info.hp_max ~= CUSTOM then
		fail("damage after reload clamped or failed: " .. dump(info))
		return
	end
	if info.health <= 40 then
		fail("health after reload damage fell to stock range: " .. dump(info))
		return
	end
	pass("damage after reload reduced health normally")

	local ok, msg = cmd("mobs_health", "list")
	if not ok or not msg or msg:find(SPECIES .. " = " .. OVERRIDE, 1, true) == nil then
		fail("override did not survive restart, list: " .. tostring(msg))
		return
	end
	pass("species override survived restart")

	local obj = core.add_entity({x = -3, y = 8.5, z = 0}, SPECIES)
	local spawned = obj and obj:get_luaentity()
	protect_from_light(spawned)
	info = mob_info(spawned)
	if not info or info.health ~= OVERRIDE or info.hp_max ~= OVERRIDE then
		fail("spawn after restart did not get override: " .. dump(info))
		return
	end
	pass("newly spawned mob after restart has override health")

	ok, msg = cmd("mobs_health", SPECIES .. " reset")
	if not ok then
		fail("reset failed: " .. tostring(msg))
		return
	end
	pass("reset species override")

	ok, msg = cmd("mobs_health", "list")
	if not ok or not msg or msg:find(SPECIES, 1, true) ~= nil then
		fail("list still shows reset species: " .. tostring(msg))
		return
	end
	pass("list no longer shows the reset species")

	obj = core.add_entity({x = 0, y = 8.5, z = 3}, SPECIES)
	spawned = obj and obj:get_luaentity()
	protect_from_light(spawned)
	info = mob_info(spawned)
	if not info or info.hp_max ~= 40 then
		fail("reset did not restore default hp_max: " .. dump(info))
		return
	end
	if info.health < 20 or info.health > 40 then
		fail("reset spawn health outside stock range: " .. dump(info))
		return
	end
	pass("reset restored default health for new spawns")

	-- Custom individual must keep its maximum after the species reset.
	info = mob_info(custom)
	if not info or info.hp_max ~= CUSTOM then
		fail("custom mob lost max after species reset: " .. dump(info))
		return
	end
	pass("custom-spawned mob kept its maximum after species reset")

	pass("phase 2 complete")
	write_file(dir .. "/done.txt", "pass\n")
end

core.register_on_joinplayer(function(player)
	if player:get_player_name() == PLAYER then
		ensure_player()
	end
end)

core.register_on_shutdown(save_custom_health_on_shutdown)

core.register_globalstep(function(dtime)

	if finished then return end

	wait = wait + dtime
	prepare_world()
	-- Keep night so tree monsters do not take light damage while the test waits.
	core.set_timeofday(0.0)
	protect_loaded_mobs()

	if not ready_at then
		if ensure_player() then
			ready_at = wait
		elseif wait > 60 then
			fail("player did not join")
			finished = true
		end
		return
	end

	if not started then
		if phase() == 1 then
			if wait < ready_at + 1 then return end
			started = true
			run_phase1()
			finished = true
			return
		end

		-- Wait until the saved custom mob is active, then check it immediately.
		local custom = first_mob(is_custom_mob)
		if custom then
			protect_from_light(custom)
			started = true
			run_phase2()
			finished = true
			return
		end

		if wait > ready_at + 15 then
			fail("custom mob did not reload")
			finished = true
		end
	end
end)
