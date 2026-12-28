-- Mobs Pathfinding: lets Mobs Redo monsters walk around walls and climb
-- stairs or ledges to reach a player. Stock Mobs Redo is not modified.

local settings = core.settings

local function setting_num(name, default)
	return tonumber(settings:get("mobs_pathfinding_" .. name)) or default
end

local enabled = settings:get_bool("mobs_pathfinding_enable") ~= false
local open_doors = settings:get_bool("mobs_pathfinding_open_doors") ~= false
local search_range = setting_num("search_range", 22)
local max_nodes = setting_num("max_nodes", 1800)
local repath_interval = setting_num("repath_interval", 0.8)
local fail_cooldown = setting_num("fail_cooldown", 2.0)
local stuck_time = setting_num("stuck_time", 0.9)
local max_step = setting_num("max_step", 1.1)
local max_drop = setting_num("max_drop", 2.0)
local searches_per_step = setting_num("searches_per_step", 3)

local floor = math.floor
local abs = math.abs
local sqrt = math.sqrt
local huge = math.huge

local searches_this_step = 0
local step_stamp = 0

local DIRS = {
	{1, 0}, {-1, 0}, {0, 1}, {0, -1}
}

local START_OFFS = {
	{0, 0}, {1, 0}, {-1, 0}, {0, 1}, {0, -1},
	{1, 1}, {1, -1}, {-1, 1}, {-1, -1}
}

-- When true, A* ignores the closed collision of unlockable doors that fit.
local door_plan = false

local function node_key(x, y, z)
	return x .. "," .. y .. "," .. z
end

local function cell_key(x, z, stand_y)
	return x .. "," .. z .. "," .. floor(stand_y * 2 + 0.5)
end

local function get_cached_node(cache, x, y, z)
	local key = node_key(x, y, z)
	local node = cache[key]
	if node then return node end
	node = core.get_node({x = x, y = y, z = z})
	cache[key] = node
	return node
end

local function node_def(node)
	return core.registered_nodes[node.name]
end

local function node_name_is_open_door(name)
	local n = #name
	if n >= 2 then
		local tail = string.sub(name, -2)
		if tail == "_c" or tail == "_d" then return true end
	end
	if n >= 5 and string.sub(name, -5) == "_open" then return true end
	return false
end

-- Bottom half of a two-node door, or the node itself.
local function door_base(cache, x, y, z)
	local node = get_cached_node(cache, x, y, z)
	if node.name == "doors:hidden" then
		return x, y - 1, z, get_cached_node(cache, x, y - 1, z)
	end
	return x, y, z, node
end

local function is_upright_door(node, def)
	if not node or node.name == "air" or node.name == "ignore" then return false end
	if node.name == "doors:hidden" then return true end
	local doors_mod = rawget(_G, "doors")
	if doors_mod and doors_mod.registered_doors and doors_mod.registered_doors[node.name] then
		return true
	end
	if doors_mod and doors_mod.registered_trapdoors and doors_mod.registered_trapdoors[node.name] then
		return false
	end
	if def and def.groups and (def.groups.trapdoor or 0) > 0 then return false end
	if def and def.groups and (def.groups.door or 0) > 0 then return true end
	return false
end

local function door_is_open(x, y, z, node, def)
	local pos = {x = x, y = y, z = z}
	local doors_mod = rawget(_G, "doors")
	if doors_mod and doors_mod.get then
		local door = doors_mod.get(pos)
		if door and door.state then
			local ok, state = pcall(door.state, door)
			if ok then return state and true or false end
		end
	end
	local meta = core.get_meta(pos)
	if meta then
		local state_str = meta:get_string("state")
		if state_str ~= "" then
			local state = tonumber(state_str)
			if state and state % 2 == 1 then return true end
			if state then return false end
		end
	end
	if node_name_is_open_door(node.name) then return true end
	if def and def.walkable == false then return true end
	return false
end

-- Locked, owned, protected, and steel doors stay shut.
local function door_is_locked(x, y, z, node, def)
	if def and def.protected then return true end
	local meta = core.get_meta({x = x, y = y, z = z})
	if meta and meta:get_string("owner") ~= "" then return true end
	if core.is_protected({x = x, y = y, z = z}, "") then return true end
	return false
end

local function door_can_open_at(cache, x, y, z)
	if not open_doors then return false end
	local bx, by, bz, base = door_base(cache, x, y, z)
	local def = node_def(base)
	if not is_upright_door(base, def) then return false end
	if door_is_locked(bx, by, bz, base, def) then return false end
	return true
end

local function closed_openable_door_at(cache, x, y, z)
	local bx, by, bz, base = door_base(cache, x, y, z)
	local def = node_def(base)
	if not is_upright_door(base, def) then return false end
	if door_is_open(bx, by, bz, base, def) then return false end
	return door_can_open_at(cache, bx, by, bz)
end

local function closed_blocked_door_at(cache, x, y, z)
	local bx, by, bz, base = door_base(cache, x, y, z)
	local def = node_def(base)
	if not is_upright_door(base, def) then return false end
	if door_is_open(bx, by, bz, base, def) then return false end
	return not door_can_open_at(cache, bx, by, bz)
end

-- Collision boxes for a node, or nil when the node does not collide.
-- Non-colliding decorations such as grass and shrubs return nil.
-- During A* planning, closed unlockable doors are ignored so the search
-- can test whether the mob fits through the doorway itself.
local function collision_boxes(cache, ix, iy, iz)
	local key = node_key(ix, iy, iz)
	local bkey = door_plan and ("B1:" .. key) or ("B0:" .. key)
	local cached = cache[bkey]
	if cached ~= nil then
		if cached == false then return false end
		if cached == 0 then return nil end
		return cached
	end

	local node = get_cached_node(cache, ix, iy, iz)
	if node.name == "ignore" then
		cache[bkey] = false
		return false
	end
	if door_plan then
		local def0 = node_def(node)
		if node.name == "doors:hidden"
		or (def0 and def0.groups and (def0.groups.door or 0) > 0) then
			if closed_openable_door_at(cache, ix, iy, iz) then
				cache[bkey] = 0
				return nil
			end
		end
	end
	local def = node_def(node)
	if not def or def.walkable == false then
		cache[bkey] = 0
		return nil
	end
	local boxes = core.get_node_boxes("collision_box", {x = ix, y = iy, z = iz}, node)
	if not boxes or #boxes == 0 then
		cache[bkey] = 0
		return nil
	end
	cache[bkey] = boxes
	return boxes
end

-- Highest collision top at world xz, or nil. ignore is true when the map is unloaded.
local function collision_top_at(cache, wx, wy_node, wz)
	local ix = floor(wx + 0.5)
	local iz = floor(wz + 0.5)
	local boxes = collision_boxes(cache, ix, wy_node, iz)
	if boxes == false then return nil, true end
	if not boxes then return nil, false end

	local best = nil
	local i, b, top
	for i = 1, #boxes do
		b = boxes[i]
		if wx >= ix + b[1] - 0.02 and wx <= ix + b[4] + 0.02
		and wz >= iz + b[3] - 0.02 and wz <= iz + b[6] + 0.02 then
			top = wy_node + b[5]
			if not best or top > best then best = top end
		end
	end
	return best, false
end

local function boxes_overlap(ax1, ay1, az1, ax2, ay2, az2, bx1, by1, bz1, bx2, by2, bz2)
	return ax1 < bx2 and ax2 > bx1 and ay1 < by2 and ay2 > by1 and az1 < bz2 and az2 > bz1
end

-- True when the mob AABB at object position (wx, feet stand handled by caller) hits collision.
local function aabb_blocked(cache, minx, miny, minz, maxx, maxy, maxz)
	local x1 = floor(minx + 0.5)
	local y1 = floor(miny + 0.5)
	local z1 = floor(minz + 0.5)
	local x2 = floor(maxx + 0.5)
	local y2 = floor(maxy + 0.5)
	local z2 = floor(maxz + 0.5)
	local x, y, z, boxes, i, b
	for z = z1, z2 do
		for y = y1, y2 do
			for x = x1, x2 do
				boxes = collision_boxes(cache, x, y, z)
				if boxes == false then return true end
				if boxes then
					for i = 1, #boxes do
						b = boxes[i]
						if boxes_overlap(
							minx, miny, minz, maxx, maxy, maxz,
							x + b[1], y + b[2], z + b[3],
							x + b[4], y + b[5], z + b[6]
						) then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

local function mob_metrics(self)
	local cb = (self.prop and self.prop.collisionbox) or self.base_colbox
		or {-0.3, -0.5, -0.3, 0.3, 0.5, 0.3}
	return cb
end

-- Place the mob collision box at cell xz with feet on stand_y.
local function box_fits_at(cache, wx, stand_y, wz, cb)
	local minx = wx + cb[1] + 0.02
	local maxx = wx + cb[4] - 0.02
	local minz = wz + cb[3] + 0.02
	local maxz = wz + cb[6] - 0.02
	local miny = stand_y + 0.04
	local maxy = stand_y + (cb[5] - cb[2]) - 0.04
	return not aabb_blocked(cache, minx, miny, minz, maxx, maxy, maxz)
end

-- Sweep the axis-aligned collision box along the travel direction.
local function box_fits_along(cache, x1, y1, z1, x2, y2, z2, cb)
	local dx = x2 - x1
	local dz = z2 - z1
	local dy = y2 - y1
	local dist = sqrt(dx * dx + dz * dz)
	local steps = math.max(2, floor(dist / 0.25) + 1)
	local i, f, x, y, z
	for i = 0, steps do
		f = i / steps
		x = x1 + dx * f
		y = y1 + dy * f
		z = z1 + dz * f
		if not box_fits_at(cache, x, y, z, cb) then
			return false
		end
	end
	return true
end

-- Check a move, including a climb or drop. The sweep uses the higher stand
-- height so a step up is not treated as a wall.
local function box_fits_move(cache, x1, y1, z1, x2, y2, z2, cb)
	if not box_fits_at(cache, x1, y1, z1, cb) then return false end
	if not box_fits_at(cache, x2, y2, z2, cb) then return false end
	local sweep_y = math.max(y1, y2)
	return box_fits_along(cache, x1, sweep_y, z1, x2, sweep_y, z2, cb)
end

local function cell_has_closed_blocked_door(cache, x, stand_y, z)
	local y0 = floor(stand_y + 0.5)
	local y
	for y = y0, y0 + 2 do
		if closed_blocked_door_at(cache, x, y, z) then
			return true
		end
	end
	return false
end

local function cell_has_closed_openable_door(cache, x, stand_y, z)
	local y0 = floor(stand_y + 0.5)
	local y
	for y = y0, y0 + 2 do
		if closed_openable_door_at(cache, x, y, z) then
			return true
		end
	end
	return false
end

-- Passage hook: closed locked doors stay solid. Unlockable doors may be
-- planned through when the setting is on; fit is checked by box_fits_move.
local function passage_allows(self, from_cell, to_cell, cache)
	if cell_has_closed_blocked_door(cache, from_cell.x, from_cell.stand_y, from_cell.z) then
		return false
	end
	if cell_has_closed_blocked_door(cache, to_cell.x, to_cell.stand_y, to_cell.z) then
		return false
	end
	if not open_doors then
		if cell_has_closed_openable_door(cache, to_cell.x, to_cell.stand_y, to_cell.z) then
			return false
		end
	end
	return true
end

local function door_step_cost(cache, cell)
	if open_doors and cell_has_closed_openable_door(cache, cell.x, cell.stand_y, cell.z) then
		return 1.6
	end
	return 0
end

-- Find a stand surface in this column near hint_y.
local function find_stand(cache, ix, iz, hint_y, step_up, drop, cb)
	local y
	local best_y = nil
	local best_dist = huge
	local top, ignore
	local y_min = floor(hint_y - drop - 1.5)
	local y_max = floor(hint_y + step_up + 1.5)

	for y = y_max, y_min, -1 do
		top, ignore = collision_top_at(cache, ix, y, iz)
		if ignore then return nil end
		if top and top >= hint_y - drop - 0.05 and top <= hint_y + step_up + 0.05 then
			if box_fits_at(cache, ix, top, iz, cb) then
				local dist = abs(top - hint_y)
				if dist < best_dist then
					best_dist = dist
					best_y = top
				end
			end
		end
	end
	return best_y
end

local function feet_y(self, pos)
	local cb = mob_metrics(self)
	return pos.y + cb[2]
end

local function horiz_dist(a, b)
	local dx = a.x - b.x
	local dz = a.z - b.z
	return sqrt(dx * dx + dz * dz)
end

-- True when a straight walk on similar ground can reach the target.
local function walk_is_clear(self, pos, target)
	door_plan = false
	local fy = feet_y(self, pos)
	local ty = target.y
	if abs(ty - fy) > 0.7 then return false end

	local dist = horiz_dist(pos, target)
	if dist < 0.4 then return true end

	local cache = {}
	local cb = mob_metrics(self)
	if not box_fits_along(cache, pos.x, fy, pos.z, target.x, fy, target.z, cb) then
		return false
	end
	local steps = math.max(2, floor(dist / 0.4))
	local i, f, x, z, stand
	for i = 1, steps do
		f = i / steps
		x = pos.x + (target.x - pos.x) * f
		z = pos.z + (target.z - pos.z) * f
		stand = find_stand(cache, floor(x + 0.5), floor(z + 0.5), fy, max_step, max_drop, cb)
		if not stand or abs(stand - fy) > 0.7 then
			return false
		end
	end
	return true
end

local function heap_push(heap, node)
	heap[#heap + 1] = node
	local i = #heap
	local parent, tmp
	while i > 1 do
		parent = floor(i / 2)
		if heap[parent].f <= heap[i].f then break end
		tmp = heap[parent]
		heap[parent] = heap[i]
		heap[i] = tmp
		i = parent
	end
end

local function heap_pop(heap)
	local top = heap[1]
	local last = heap[#heap]
	heap[#heap] = nil
	if #heap == 0 then return top end
	heap[1] = last
	local i = 1
	local left, right, smallest, tmp
	while true do
		left = i * 2
		right = left + 1
		smallest = i
		if left <= #heap and heap[left].f < heap[smallest].f then smallest = left end
		if right <= #heap and heap[right].f < heap[smallest].f then smallest = right end
		if smallest == i then break end
		tmp = heap[i]
		heap[i] = heap[smallest]
		heap[smallest] = tmp
		i = smallest
	end
	return top
end

local function reconstruct(came, key)
	local path = {}
	while key do
		table.insert(path, 1, came[key].pos)
		key = came[key].prev
	end
	return path
end

-- Pick a start cell the mob can actually stand in. Rounding can snap a mob
-- pressed against a wall or jamb into the solid neighbour.
local function resolve_start_cell(cache, start_pos, start_feet, cb)
	local sx = floor(start_pos.x + 0.5)
	local sz = floor(start_pos.z + 0.5)
	local stand = find_stand(cache, sx, sz, start_feet, 0.6, 1.2, cb)
	if stand and box_fits_at(cache, sx, stand, sz, cb) then
		return sx, sz, stand
	end

	local best_x, best_z, best_stand, best_dist
	local i, ox, oz, nx, nz, nstand, dx, dz, dist
	local ax = floor(start_pos.x)
	local az = floor(start_pos.z)
	for i = 1, #START_OFFS do
		ox = START_OFFS[i][1]
		oz = START_OFFS[i][2]
		nx = sx + ox
		nz = sz + oz
		nstand = find_stand(cache, nx, nz, start_feet, 0.6, 1.2, cb)
		if nstand and box_fits_at(cache, nx, nstand, nz, cb) then
			dx = nx - start_pos.x
			dz = nz - start_pos.z
			dist = dx * dx + dz * dz
			if not best_dist or dist < best_dist then
				best_dist = dist
				best_x, best_z, best_stand = nx, nz, nstand
			end
		end
		if ax ~= sx or az ~= sz then
			nx = ax + ox
			nz = az + oz
			nstand = find_stand(cache, nx, nz, start_feet, 0.6, 1.2, cb)
			if nstand and box_fits_at(cache, nx, nstand, nz, cb) then
				dx = nx - start_pos.x
				dz = nz - start_pos.z
				dist = dx * dx + dz * dz
				if not best_dist or dist < best_dist then
					best_dist = dist
					best_x, best_z, best_stand = nx, nz, nstand
				end
			end
		end
	end
	if best_stand then
		return best_x, best_z, best_stand
	end
	if not stand then
		stand = start_feet
	end
	return sx, sz, stand
end

-- A* over standable cells. Returns a list of {x, y, z, stand_y} or nil.
local function find_path(self, start_pos, target_pos)
	local cache = {}
	local cb = mob_metrics(self)
	local start_feet = feet_y(self, start_pos)
	door_plan = open_doors
	local sx, sz, start_stand = resolve_start_cell(cache, start_pos, start_feet, cb)

	local goal_x = target_pos.x
	local goal_z = target_pos.z
	local goal_feet = target_pos.y

	local open = {}
	local came = {}
	local gscore = {}
	local closed = {}
	local start_key = cell_key(sx, sz, start_stand)
	local start_node = {
		x = sx, z = sz, stand_y = start_stand,
		g = 0,
		f = abs(sx - goal_x) + abs(sz - goal_z) + abs(start_stand - goal_feet),
		key = start_key
	}
	heap_push(open, start_node)
	gscore[start_key] = 0
	came[start_key] = {pos = {x = sx, y = start_stand, z = sz, stand_y = start_stand}, prev = nil}

	local visited = 0
	local best_key = start_key
	local best_score = start_node.f
	local current, i, dir, nx, nz, nstand, nkey, tentative, h, step_cost
	local drop = self.fear_height and self.fear_height > 0 and math.min(max_drop, self.fear_height) or max_drop
	local climb = max_step
	if self.jump_height and self.jump_height <= 0 then climb = 0.6 end

	while #open > 0 and visited < max_nodes do
		current = heap_pop(open)
		if not closed[current.key] then
			closed[current.key] = true
			visited = visited + 1

			local goal_dx = current.x - goal_x
			local goal_dz = current.z - goal_z
			local goal_dy = current.stand_y - goal_feet
			local goal_dist = sqrt(goal_dx * goal_dx + goal_dz * goal_dz)
			if goal_dist <= 1.4 and abs(goal_dy) <= 1.0 then
				door_plan = false
				return reconstruct(came, current.key)
			end

			if current.f < best_score then
				best_score = current.f
				best_key = current.key
			end

			if abs(current.x - sx) <= search_range and abs(current.z - sz) <= search_range then
				for i = 1, #DIRS do
					dir = DIRS[i]
					nx = current.x + dir[1]
					nz = current.z + dir[2]
					nstand = find_stand(cache, nx, nz, current.stand_y, climb, drop, cb)
					if nstand
					and passage_allows(self, current, {x = nx, z = nz, stand_y = nstand}, cache)
					and box_fits_move(cache, current.x, current.stand_y, current.z, nx, nstand, nz, cb) then
						nkey = cell_key(nx, nz, nstand)
						if not closed[nkey] then
							step_cost = 1 + abs(nstand - current.stand_y) * 0.35
								+ door_step_cost(cache, {x = nx, z = nz, stand_y = nstand})
							tentative = current.g + step_cost
							if not gscore[nkey] or tentative < gscore[nkey] then
								gscore[nkey] = tentative
								h = abs(nx - goal_x) + abs(nz - goal_z) + abs(nstand - goal_feet)
								came[nkey] = {
									pos = {x = nx, y = nstand, z = nz, stand_y = nstand},
									prev = current.key
								}
								heap_push(open, {
									x = nx, z = nz, stand_y = nstand,
									g = tentative, f = tentative + h, key = nkey
								})
							end
						end
					end
				end
			end
		end
	end

	-- No complete path. Do not walk a partial path toward an unreachable player.
	door_plan = false
	return nil
end

local function current_speed(self)
	local vel = self.object:get_velocity()
	local speed = 0
	if vel then
		speed = sqrt(vel.x * vel.x + vel.z * vel.z)
	end
	if speed < 0.2 then
		speed = self.run_velocity or self.walk_velocity or 1
	end
	return speed
end

local function chase_speed(self)
	-- Keep whatever speed Mobs Redo (and stamina) already chose this step.
	local speed = current_speed(self)
	local run = self.run_velocity or speed
	if speed > run + 0.05 then
		return speed
	end
	if self.stamina_base_run and self.stamina_state == "sprint" then
		return math.max(speed, self.stamina_base_run)
	end
	return math.max(speed, math.min(run, speed > 0.2 and speed or run))
end

local function advance_path(self, pos)
	local path = self.pf_path
	if not path then return end
	local feet = feet_y(self, pos)
	while self.pf_index <= #path do
		local wp = path[self.pf_index]
		if horiz_dist(pos, wp) < 0.45 and abs(feet - wp.stand_y) < 0.7 then
			self.pf_index = self.pf_index + 1
		else
			break
		end
	end
end

local function try_open_door_at(cache, x, y, z)
	if not closed_openable_door_at(cache, x, y, z) then
		return false
	end
	local bx, by, bz, base = door_base(cache, x, y, z)
	local pos = {x = bx, y = by, z = bz}
	local def = node_def(base)
	if door_is_open(bx, by, bz, base, def) then
		return true
	end

	local doors_mod = rawget(_G, "doors")
	if doors_mod and doors_mod.get then
		local door = doors_mod.get(pos)
		if door and door.open then
			door:open()
			base = core.get_node(pos)
			def = node_def(base)
			if door_is_open(bx, by, bz, base, def) then
				return true
			end
		end
	end

	if doors_mod and doors_mod.door_toggle then
		base = core.get_node(pos)
		def = node_def(base)
		if not door_is_open(bx, by, bz, base, def) then
			doors_mod.door_toggle(pos, base, nil)
			base = core.get_node(pos)
			def = node_def(base)
			if door_is_open(bx, by, bz, base, def) then
				return true
			end
		end
	end

	if def and def.on_rightclick then
		base = core.get_node(pos)
		def = node_def(base)
		if def and not door_is_open(bx, by, bz, base, def) then
			def.on_rightclick(pos, base, nil)
			base = core.get_node(pos)
			def = node_def(base)
		end
	end
	base = core.get_node(pos)
	cache[node_key(bx, by, bz)] = base
	cache[node_key(bx, by + 1, bz)] = core.get_node({x = bx, y = by + 1, z = bz})
	return door_is_open(bx, by, bz, base, node_def(base))
end

local function open_door_in_column(cache, x, stand_y, z)
	local y0 = floor(stand_y + 0.5)
	local y
	for y = y0, y0 + 2 do
		if try_open_door_at(cache, x, y, z) then
			return true
		end
	end
	return false
end

-- Open a closed unlockable door on the way to the next waypoint.
local function open_doors_ahead(self, pos, wp)
	if not open_doors or not wp then return end
	local cache = {}
	local feet = feet_y(self, pos)
	open_door_in_column(cache, floor(wp.x + 0.5), wp.stand_y or feet, floor(wp.z + 0.5))
	open_door_in_column(cache, floor(pos.x + 0.5), feet, floor(pos.z + 0.5))

	local dx = wp.x - pos.x
	local dz = wp.z - pos.z
	local dist = sqrt(dx * dx + dz * dz)
	if dist < 0.2 then return end
	local steps = math.max(2, floor(dist / 0.4) + 1)
	local i, f, x, z
	for i = 1, steps do
		f = i / steps
		x = pos.x + dx * f
		z = pos.z + dz * f
		open_door_in_column(cache, floor(x + 0.5), feet, floor(z + 0.5))
	end
end

local function steer_along_path(self, pos)
	local path = self.pf_path
	if not path or self.pf_index > #path then
		self.pf_path = nil
		self.pathfinding_state = ""
		return false
	end

	advance_path(self, pos)
	if self.pf_index > #path then
		self.pf_path = nil
		self.pathfinding_state = ""
		return false
	end

	local wp = path[self.pf_index]
	open_doors_ahead(self, pos, wp)
	-- Face the current step immediately so Mobs Redo cannot keep walking at the player.
	self:yaw_to_pos({x = wp.x, y = pos.y, z = wp.z}, 0, 0)

	local speed = chase_speed(self)
	self:set_velocity(speed)
	self:set_animation("run")

	local feet = feet_y(self, pos)
	if wp.stand_y > feet + 0.45 and self.touching_ground
	and horiz_dist(pos, wp) < 1.4 then
		self:do_jump()
	end

	self.pathfinding_state = "path"
	return true
end

local function wants_path(self, pos, target)
	if abs(target.y - feet_y(self, pos)) > 0.7 then
		return true
	end
	if not walk_is_clear(self, pos, target) then
		return true
	end
	if (self.pf_stuck or 0) >= stuck_time then
		return true
	end
	return false
end

local function update_stuck(self, pos, dtime)
	local last = self.pf_last
	if last then
		local moved = abs(pos.x - last.x) + abs(pos.y - last.y) + abs(pos.z - last.z)
		if moved / math.max(dtime, 0.001) < 0.45 then
			self.pf_stuck = (self.pf_stuck or 0) + dtime
		else
			self.pf_stuck = 0
		end
	end
	self.pf_last = {x = pos.x, y = pos.y, z = pos.z}
end

local function maybe_search(self, pos, target)
	local now = core.get_us_time() / 1000000
	if self.pf_next_search and now < self.pf_next_search then
		return
	end
	if searches_this_step >= searches_per_step then
		return
	end

	searches_this_step = searches_this_step + 1
	local path = find_path(self, pos, target)
	if path and #path > 0 then
		self.pf_path = path
		self.pf_index = 1
		self.pf_fail = 0
		self.pf_next_search = now + repath_interval
		self.pf_target = {x = target.x, y = target.y, z = target.z}
		advance_path(self, pos)
		self.pathfinding_state = "path"
	else
		self.pf_fail = (self.pf_fail or 0) + 1
		self.pf_next_search = now + fail_cooldown
		-- Keep a climb already in progress if the new search fails, unless stuck.
		if not self.pf_path or (self.pf_stuck or 0) >= stuck_time then
			if (self.pf_stuck or 0) >= stuck_time then
				self.pf_path = nil
			end
			self.pathfinding_state = "nopath"
		end
	end
end

local function pathfind_step(self, dtime)
	if not enabled then return end
	if self.type ~= "monster" then return end
	if self.fly or self.swims then return end
	if self.state ~= "attack" or not self.attack then return end
	if not (self.attack.is_player and self.attack:is_player()) then return end

	local pos = self.object:get_pos()
	local target = self.attack:get_pos()
	if not pos or not target then return end

	update_stuck(self, pos, dtime)

	local clear = walk_is_clear(self, pos, target)
	-- A stuck monster still searches even if the straight-line check looks clear.
	-- Blind chase can otherwise keep walking into a wall corner beside an opening.
	if clear and abs(target.y - feet_y(self, pos)) <= 0.7
	and (self.pf_stuck or 0) < stuck_time then
		self.pf_path = nil
		self.pathfinding_state = ""
		return
	end

	if self.pf_path then
		local dest = self.pf_target
		local target_moved = dest and (horiz_dist(dest, target) > 2.2 or abs(dest.y - target.y) > 1.2)
		if self.touching_ground and (target_moved or (self.pf_stuck or 0) >= stuck_time) then
			self.pf_next_search = 0
			maybe_search(self, pos, target)
		end
		if steer_along_path(self, pos) then
			return
		end
	end

	if wants_path(self, pos, target) and self.touching_ground ~= false then
		maybe_search(self, pos, target)
		if self.pf_path and steer_along_path(self, pos) then
			return
		end
		-- Unreachable: do not keep pushing or spinning against the obstacle.
		if self.pathfinding_state == "nopath" then
			local close = horiz_dist(pos, target) < 3.5
			if close and target.y > feet_y(self, pos) + 1.5 then
				self:set_velocity(0)
				self:set_animation("stand")
			end
		end
	end
end

local function wrap_monster(def)
	local original_on_step = def.on_step

	def.on_step = function(self, dtime, moveresult)
		local result = original_on_step(self, dtime, moveresult)
		pathfind_step(self, dtime)
		return result
	end
end

core.register_globalstep(function()
	local stamp = core.get_us_time()
	if stamp ~= step_stamp then
		step_stamp = stamp
		searches_this_step = 0
	end
end)

core.register_on_mods_loaded(function()
	local count = 0
	for name, def in pairs(core.registered_entities) do
		if def.run_velocity and def.walk_velocity and def.set_velocity then
			wrap_monster(def)
			count = count + 1
		end
	end
	core.log("action", "[mobs_pathfinding] watching " .. count .. " mob types")
end)
