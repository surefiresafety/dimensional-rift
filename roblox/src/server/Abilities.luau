--!strict
-- Every technique type, resolved on the server. Each handler is the web
-- build's version of that type with distances scaled to studs. What moves on
-- screen in the browser (petals falling, a beam turning) is timed here and
-- drawn by the client's Fx.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Rules = require(Shared.Rules)
local RulesData = require(Shared.Data.Rules)
local Skills = require(Shared.Data.Skills)
local Styles = require(Shared.Data.Styles)
local Remotes = require(Shared.Remotes)

local Combat = require(script.Parent.Combat)
local Projectiles = require(script.Parent.Projectiles)

local STUDS = Config.STUDS_PER_UNIT
local CooldownRemote = Remotes.get("Cooldown")

type Ctx = {
	ps: Combat.PState,
	s: any,
	id: string,
	root: BasePart,
	hum: Humanoid,
	origin: Vector3, -- chest height
	dir: Vector3, -- aim, unit
	flat: Vector3, -- aim on the ground plane, unit
	B: number, -- output multiplier (1 until output charge is ported)
}

local function colorOf(s: any): number
	return s.color or RulesData.NATURE[s.nature].color
end

local function onHitOf(s: any, extra: Rules.OnHit?): Rules.OnHit
	local o: any = table.clone(s.onHit or {})
	if s.knock and o.knock == nil then
		o.knock = s.knock
	end
	if s.ignoreDef then
		o.ignoreDef = true
	end
	if extra then
		for k, v in extra :: any do
			o[k] = v
		end
	end
	return o
end

local function hit(c: Ctx, e: Combat.Enemy, power: number, from: Vector3?, extra: Rules.OnHit?)
	Combat.hitEnemy(e, power, c.s.nature, from or c.root.Position, onHitOf(c.s, extra), c.ps)
end

local function alive(c: Ctx): boolean
	return c.hum.Health > 0 and c.root.Parent ~= nil
end

--- Runs `fn` `times` times, `every` seconds apart, for as long as the caster
--- is standing. The first run is immediate.
local function pulse(c: Ctx, times: number, every: number, fn: (number) -> ())
	task.spawn(function()
		for i = 1, times do
			if not alive(c) then
				return
			end
			fn(i)
			task.wait(every)
		end
	end)
end

local function hitArea(c: Ctx, at: Vector3, radius: number, power: number, extra: Rules.OnHit?)
	for _, e in Combat.enemiesNear(at, radius) do
		hit(c, e, power, at, extra)
	end
end

local function blast(c: Ctx, at: Vector3, radius: number, power: number)
	Combat.fx("ring", { at = at, radius = radius, color = colorOf(c.s) })
	Combat.fx("burst", { at = at, color = colorOf(c.s), count = 14 })
	hitArea(c, at, radius, power, { knock = if c.s.onHit then c.s.onHit.knock or 12 else 12 })
end

local function turned(v: Vector3, angle: number): Vector3
	return CFrame.fromAxisAngle(Vector3.yAxis, angle) * v
end

--- Where an aimed area lands: on the enemy you are looking at, else out ahead.
local function aimSpot(c: Ctx, range: number): Vector3
	local best, score = nil, 0.55
	for _, e in Combat.enemiesNear(c.root.Position, (range + 3) * STUDS) do
		local to = (e.root.Position - c.root.Position) * Vector3.new(1, 0, 1)
		local k = if to.Magnitude < 2 * STUDS then 1 else to.Unit:Dot(c.flat)
		if k > score then
			best, score = e, k
		end
	end
	return if best then best.root.Position else c.root.Position + c.flat * range * STUDS * 0.8
end

--- A patch of ground that does something to whoever stands on it.
local function dropZone(c: Ctx, at: Vector3, z: any)
	local radius = z.radius * STUDS
	local tick = z.tick or 0.5
	Combat.fx("zone", { at = at, radius = radius, color = colorOf(c.s), duration = z.duration })
	pulse(c, math.max(1, math.floor(z.duration / tick)), tick, function()
		if z.heal and (c.root.Position - at).Magnitude < radius then
			c.hum.Health = math.min(c.hum.MaxHealth, c.hum.Health + z.heal)
		end
		if z.hide and (c.root.Position - at).Magnitude < radius then
			c.ps.evadeUntil = math.max(c.ps.evadeUntil, Combat.now() + tick)
		end
		for _, e in Combat.enemiesNear(at, radius) do
			if z.slow then
				e.status.slow = math.max(e.status.slow or 0, tick + 0.3)
			end
			if z.pull and not e.t.boss then
				local to = (at - e.root.Position) * Vector3.new(1, 0, 1)
				local step = math.min(to.Magnitude, z.pull * tick * STUDS)
				if step > 0.5 then
					e.root.CFrame += to.Unit * step
				end
			end
			if (z.power or 0) > 0 then
				hit(c, e, z.power * c.B, nil)
			end
		end
	end)
	if z.burst then
		task.delay(z.duration, function()
			if alive(c) then
				Combat.fx("ring", { at = at, radius = radius * 1.2, color = colorOf(c.s) })
				hitArea(c, at, radius, z.burst * c.B, { knock = 16 })
			end
		end)
	end
end

local handlers: { [string]: (Ctx) -> boolean? } = {}

handlers.shot = function(c)
	local s = c.s
	local n = s.count or 1
	local spread = s.spread or 0
	for i = 1, n do
		local dir = c.dir
		if spread > 6 then
			dir = turned(c.flat, i / n * math.pi * 2)
		elseif n > 1 then
			dir = turned(c.dir, ((i - 1) / (n - 1) - 0.5) * spread)
		end
		if s.flat then
			dir = (dir * Vector3.new(1, 0, 1)).Unit
		elseif s.homing then
			-- A seeking shot is simply sent at someone in front of you.
			local list = Combat.enemiesNear(c.root.Position, 26 * STUDS)
			local e = if #list > 0 then list[(i - 1) % #list + 1] else nil
			if e then
				dir = (e.root.Position - c.origin).Unit
			end
		end
		Projectiles.fire({
			pos = c.origin + dir * STUDS,
			vel = dir * s.speed * STUDS + (if s.arc then Vector3.new(0, 4 * STUDS, 0) else Vector3.zero),
			radius = s.radius * STUDS,
			gravity = if s.arc then 14 * STUDS else 0,
			life = 2.6,
			hitsEnemies = true,
			pierce = if s.pierce then 99 else 0,
			color = colorOf(s),
			onHitEnemy = function(e, at)
				if s.aoe then
					Combat.fx("ring", { at = at, radius = s.aoe * STUDS, color = colorOf(s) })
					hitArea(c, at, s.aoe * STUDS, s.power * c.B)
				else
					hit(c, e, s.power * c.B, at)
				end
				if s.linger then
					dropZone(c, at, s.linger)
				end
			end,
		})
	end
	return true
end

handlers.melee = function(c)
	local s = c.s
	local reach = s.range * STUDS
	pulse(c, s.hits or 1, 0.075, function()
		Combat.fx(
			"slash",
			{ at = c.root.Position + c.flat * STUDS * 1.4, dir = c.flat, reach = reach, color = colorOf(s) }
		)
		for _, e in Combat.enemiesNear(c.root.Position, reach) do
			local to = (e.root.Position - c.root.Position) * Vector3.new(1, 0, 1)
			if to.Magnitude < 1.2 * STUDS or to.Unit:Dot(c.flat) >= s.arc then
				hit(c, e, s.power * c.B)
			end
		end
	end)
	return true
end

handlers.cone = function(c)
	local s = c.s
	Combat.fx("slash", { at = c.origin, dir = c.flat, reach = s.range * STUDS, color = colorOf(s) })
	for _, e in Combat.enemiesNear(c.root.Position, s.range * STUDS) do
		local to = (e.root.Position - c.root.Position) * Vector3.new(1, 0, 1)
		if to.Magnitude < 1.4 * STUDS or to.Unit:Dot(c.flat) >= s.arc then
			hit(c, e, s.power * c.B)
		end
	end
	return true
end

-- Walls stop a dash or a teleport.
local function clearPath(c: Ctx, from: Vector3, to: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	for _, inst in { c.ps.player.Character :: Instance?, workspace:FindFirstChild("Enemies") } do
		if inst then
			table.insert(ignore, inst)
		end
	end
	params.FilterDescendantsInstances = ignore
	local r = workspace:Raycast(from, to - from, params)
	if r then
		return r.Position - (to - from).Unit * 2
	end
	return to
end

handlers.dash = function(c)
	local s = c.s
	local start = c.root.Position
	local finish = clearPath(c, start, start + c.flat * s.range * STUDS)
	c.ps.invulnUntil = math.max(c.ps.invulnUntil, Combat.now() + 0.34)
	c.root.CFrame = CFrame.lookAt(finish, finish + c.flat)
	Combat.fx("dash", { from = start, to = finish, color = colorOf(s) })
	for _, e in table.clone(Combat.enemies) do
		if not e.dead and Projectiles.segDistance(start, finish, e.root.Position) < (1.9 + (e.t.size or 1)) * STUDS then
			hit(c, e, s.power * c.B, start)
		end
	end
	if s.trail then
		for i = 1, 3 do
			dropZone(c, start:Lerp(finish, i / 4), s.trail)
		end
	end
	return true
end

handlers.slam = function(c)
	local s = c.s
	local start = c.root.Position
	local spot = aimSpot(c, s.range)
	local flat = (spot - start) * Vector3.new(1, 0, 1)
	if flat.Magnitude > s.range * STUDS then
		flat = flat.Unit * s.range * STUDS
	end
	local finish = clearPath(c, start, start + flat)
	c.ps.invulnUntil = math.max(c.ps.invulnUntil, Combat.now() + 0.5)
	c.root.AssemblyLinearVelocity = Vector3.new(0, 18 * STUDS, 0)
	task.delay(0.4, function()
		if alive(c) then
			c.root.AssemblyLinearVelocity = Vector3.zero
			c.root.CFrame = CFrame.lookAt(finish, finish + c.flat)
			blast(c, finish, s.radius * STUDS, s.power * c.B)
		end
	end)
	return true
end

handlers.nova = function(c)
	local s = c.s
	local n = s.rings or 1
	task.delay(s.wind or 0, function()
		pulse(c, n, s.every or 0.3, function(i)
			local r = s.radius * STUDS * (if n > 1 and s.every then 0.45 + 0.55 * i / n else 1)
			Combat.fx("ring", { at = c.root.Position, radius = r, color = colorOf(s) })
			hitArea(c, c.root.Position, r, s.power * c.B)
		end)
	end)
	return true
end

handlers.beam = function(c)
	local s = c.s
	local n = s.fan or 1
	task.delay(s.wind or 0, function()
		if not alive(c) then
			return
		end
		local from = c.root.Position + Vector3.new(0, 1.5, 0)
		for i = 1, n do
			local dir = if n > 1 then turned(c.dir, ((i - 1) / (n - 1) - 0.5) * 0.7) else c.dir
			local to = from + dir * s.range * STUDS
			Combat.fx("beam", { from = from, to = to, color = colorOf(s), width = s.radius * STUDS, life = 0.45 })
			for _, e in table.clone(Combat.enemies) do
				if
					not e.dead
					and Projectiles.segDistance(from, to, e.root.Position) < (s.radius + (e.t.size or 1)) * STUDS
				then
					hit(c, e, s.power * c.B, from)
				end
			end
		end
	end)
	return true
end

handlers.sweep = function(c)
	local s = c.s
	local steps = 8
	local struck: { [any]: boolean } = {}
	pulse(c, steps, s.over / steps, function(i)
		local dir = turned(c.flat, s.arc * (0.5 - (i - 0.5) / steps))
		local from = c.root.Position
		local to = from + dir * s.range * STUDS
		Combat.fx("beam", { from = from, to = to, color = colorOf(s), width = s.width * STUDS * 0.5, life = 0.2 })
		for _, e in Combat.enemiesNear(from, s.range * STUDS) do
			local way = (e.root.Position - from) * Vector3.new(1, 0, 1)
			local inBeam = way.Magnitude < 2 * STUDS or way.Unit:Dot(dir) > math.cos(s.arc / steps)
			if inBeam and not struck[e] then
				struck[e] = true
				hit(c, e, s.power * c.B, from)
			end
		end
	end)
	return true
end

handlers.zone = function(c)
	dropZone(c, if c.s.at == "self" then c.root.Position else aimSpot(c, c.s.range), c.s)
	return true
end

handlers.rain = function(c)
	local s = c.s
	local centre = aimSpot(c, s.range)
	pulse(c, s.count, s.over / s.count, function(i)
		local near = Combat.enemiesNear(centre, (s.radius + 2) * STUDS)
		local at: Vector3
		if #near > 0 and math.random() < 0.45 then
			at = near[math.random(#near)].root.Position
		else
			local r = s.radius * STUDS * math.sqrt(math.random())
			at = centre + Vector3.new(math.cos(i * 2.4) * r, 0, math.sin(i * 2.4) * r)
		end
		blast(c, at, (s.blast or 2.6) * STUDS, s.power * c.B)
	end)
	return true
end

handlers.spikes = function(c)
	local s = c.s
	local radius = s.radius * STUDS
	local struck: { [any]: boolean } = {}
	local base = c.root.Position
	pulse(c, s.count, if s.circle then 0 else 0.05, function(i)
		local at = if s.circle
			then base + turned(c.flat, i / s.count * math.pi * 2) * s.range * STUDS
			else base + c.flat * (1.5 + (s.range - 1.5) * i / s.count) * STUDS
		Combat.fx("burst", { at = at, color = colorOf(s), count = 6 })
		for _, e in Combat.enemiesNear(at, radius) do
			if not struck[e] then
				struck[e] = true
				hit(c, e, s.power * c.B, at)
			end
		end
	end)
	if s.linger then
		local z = table.clone(s.linger)
		z.radius = z.radius or s.radius
		dropZone(c, base + c.flat * s.range * 0.5 * STUDS, z)
	end
	return true
end

handlers.chain = function(c)
	local s = c.s
	local from = c.origin
	local struck: { [any]: boolean } = {}
	local reach = s.range * STUDS
	for i = 1, s.jumps do
		local best: Combat.Enemy?, bestD = nil, reach
		for _, e in Combat.enemiesNear(from, reach) do
			local d = (e.root.Position - from).Magnitude
			if not struck[e] and d < bestD then
				best, bestD = e, d
			end
		end
		if not best then
			return i > 1
		end
		struck[best] = true
		local to = best.root.Position
		Combat.fx("beam", { from = from, to = to, color = colorOf(s), width = 0.5, life = 0.3 })
		hit(c, best, s.power * c.B, from)
		from = to
	end
	return true
end

handlers.yank = function(c)
	local s = c.s
	local n = s.many or 1
	local caught = {}
	for _, e in Combat.enemiesNear(c.root.Position, s.range * STUDS) do
		local to = (e.root.Position - c.root.Position) * Vector3.new(1, 0, 1)
		if to.Magnitude < 3 * STUDS or to.Unit:Dot(c.flat) > (if n > 1 then 0.2 else 0.6) then
			table.insert(caught, { e = e, d = to.Magnitude })
		end
	end
	if #caught == 0 then
		return false
	end
	table.sort(caught, function(a, b)
		return a.d < b.d
	end)
	for i = 1, math.min(n, #caught) do
		local e = caught[i].e
		Combat.fx("beam", { from = c.origin, to = e.root.Position, color = colorOf(s), width = 0.4, life = 0.3 })
		if not e.t.boss then
			local side = turned(c.flat, (i - 1) * 0.5)
			e.root.CFrame = CFrame.new(c.root.Position + side * 2.2 * STUDS)
		end
		e.status.root = math.max(e.status.root or 0, 0.6)
		hit(c, e, s.power * c.B, nil)
	end
	if s.sweep and s.sweep > 0 then
		hitArea(c, c.root.Position, s.sweep * STUDS, s.power * 0.6 * c.B, { knock = 14 })
	end
	return true
end

--- The enemy nearest the aim line, inside `range` studs and a forward cone.
local function aimed(c: Ctx, range: number): Combat.Enemy?
	local best, bestScore = nil, math.huge
	for _, e in Combat.enemies do
		if not e.dead then
			local to = e.root.Position - c.origin
			local d = to.Magnitude
			if d <= range and d > 0.1 and to.Unit:Dot(c.dir) > 0.6 then
				local score = Projectiles.segDistance(c.origin, c.origin + c.dir * range, e.root.Position) + d * 0.1
				if score < bestScore then
					best, bestScore = e, score
				end
			end
		end
	end
	return best
end

handlers.teleport = function(c)
	local s = c.s
	local start = c.root.Position
	local e = if s.swap or s.behind or s.power then aimed(c, s.range * STUDS) else nil
	local finish: Vector3
	if e and s.swap and not e.t.boss then
		finish = e.root.Position
		e.root.CFrame = CFrame.new(start)
	elseif e then
		finish = e.root.Position + c.flat * (1.6 + (e.t.size or 1)) * STUDS
	else
		finish = clearPath(c, start, start + c.flat * s.range * STUDS)
	end
	local face = if e then e.root.Position * Vector3.new(1, 0, 1) + Vector3.new(0, finish.Y, 0) else finish + c.flat
	c.root.CFrame = CFrame.lookAt(finish, if (face - finish).Magnitude > 0.1 then face else finish + c.flat)
	c.ps.invulnUntil = math.max(c.ps.invulnUntil, Combat.now() + 0.3)
	c.ps.decoy = c.ps.decoy or s.decoy == true
	Combat.fx("dash", { from = start, to = finish, color = colorOf(s) })
	if e and (s.power or 0) > 0 then
		hit(c, e, s.power * c.B, finish)
	end
	return true
end

handlers.buff = function(c)
	local s = c.s
	c.ps.buff = {
		untilT = Combat.now() + s.duration * c.B,
		dmgMul = s.dmgMul or 1,
		speedMul = s.speedMul or 1,
		costMul = s.costMul or 1,
		regen = s.regen or 0,
		leech = 0,
		aura = s.aura,
		auraNext = 0,
		nature = s.nature,
	}
	Combat.fx("aura", { player = c.ps.player, color = colorOf(s), duration = s.duration * c.B })
	return true
end

handlers.heal = function(c)
	if not c.s.refresh and c.hum.Health >= c.hum.MaxHealth then
		return false
	end
	local amount = Rules.round(c.hum.MaxHealth * c.s.percent * c.B)
	c.hum.Health = math.min(c.hum.MaxHealth, c.hum.Health + amount)
	if c.s.refresh then
		for key in table.clone(c.ps.cooldowns) do
			c.ps.cooldowns[key] = nil
			CooldownRemote:FireClient(c.ps.player, key, 0, 0)
		end
	end
	Combat.fx("number", { at = c.root.Position + Vector3.new(0, 3, 0), text = "+" .. amount, tone = "heal" })
	Combat.fx("ring", { at = c.root.Position, radius = 3 * STUDS, color = 0x56e39f })
	return true
end

handlers.shield = function(c)
	local s = c.s
	c.ps.shield = Rules.round(s.charges * c.B)
	c.ps.shieldUntil = Combat.now() + s.duration
	c.ps.shieldReflect = (s.reflect or 0) * c.B
	if s.heal and c.hum.Health < c.hum.MaxHealth then
		local back = math.min(c.hum.MaxHealth - c.hum.Health, Rules.round(s.heal * c.B))
		c.hum.Health += back
		Combat.fx("number", { at = c.root.Position + Vector3.new(0, 3, 0), text = "+" .. back, tone = "heal" })
	end
	Combat.fx("shield", { player = c.ps.player, color = colorOf(s), duration = s.duration })
	return true
end

handlers.evade = function(c)
	c.ps.evadeUntil = Combat.now() + (c.s.duration or 3)
	Combat.fx("aura", { player = c.ps.player, color = colorOf(c.s), duration = c.s.duration or 3 })
	return true
end

handlers.freeze = function(c)
	local s = c.s
	Combat.fx("flash", { color = 0x9fd6ff, duration = s.duration })
	for _, e in Combat.enemies do
		e.status.stun = math.max(e.status.stun or 0, s.duration * (if e.t.boss then 0.5 else 1))
	end
	return true
end

handlers.rewind = function(c)
	local snap = Rules.rewindSnapshot(c.ps.history, Combat.now(), c.s.seconds)
	if not snap then
		return false
	end
	local start = c.root.Position
	local to = Vector3.new(snap.x, snap.y, snap.z)
	c.root.CFrame = CFrame.lookAt(to, to + c.flat)
	c.hum.Health = math.max(c.hum.Health, snap.hp)
	c.ps.invulnUntil = math.max(c.ps.invulnUntil, Combat.now() + 0.5)
	table.clear(c.ps.history)
	Combat.fx("dash", { from = start, to = to, color = colorOf(c.s) })
	return true
end

handlers.orbit = function(c)
	local s = c.s
	Combat.fx("aura", { player = c.ps.player, color = colorOf(s), duration = s.duration })
	pulse(c, math.floor(s.duration / 0.45), 0.45, function()
		hitArea(c, c.root.Position, (s.radius + 0.5) * STUDS, s.power * c.B, { knock = 7 })
	end)
	return true
end

handlers.mark = function(c)
	local s = c.s
	local caught = Combat.enemiesNear(c.root.Position, s.range * STUDS)
	if #caught == 0 then
		return false
	end
	for _, e in caught do
		Combat.fx("burst", { at = e.root.Position, color = colorOf(s), count = 6 })
	end
	task.delay(s.delay, function()
		for _, e in caught do
			if not e.dead then
				Combat.fx("ring", { at = e.root.Position, radius = 2 * STUDS, color = colorOf(s) })
				hit(c, e, s.power * c.B, nil)
			end
		end
	end)
	return true
end

handlers.lift = function(c)
	local s = c.s
	local caught = Combat.enemiesNear(c.root.Position, s.radius * STUDS)
	if #caught == 0 then
		return false
	end
	Combat.fx("ring", { at = c.root.Position, radius = s.radius * STUDS, color = colorOf(s) })
	for _, e in caught do
		e.status.root = math.max(e.status.root or 0, s.hold)
		if not e.t.boss then
			e.root:ApplyImpulse(Vector3.new(0, 20 * STUDS, 0) * e.root.AssemblyMass)
		end
	end
	task.delay(s.hold, function()
		for _, e in caught do
			if not e.dead then
				hit(c, e, s.power * c.B, nil)
			end
		end
	end)
	return true
end

handlers.echo = function(c)
	c.ps.echoUntil = Combat.now() + c.s.duration
	c.ps.echoMul = c.s.mul
	Combat.fx("aura", { player = c.ps.player, color = colorOf(c.s), duration = c.s.duration })
	return true
end

-- In the browser this rewards tapping in time; here it is one clean beat.
handlers.beat = function(c)
	blast(c, c.root.Position, c.s.radius * STUDS, c.s.power * c.B)
	return true
end

handlers.rose = function(c)
	local s = c.s
	pulse(c, s.waves, 0.45, function(i)
		blast(c, c.root.Position, s.radius * STUDS * i / s.waves, s.power * c.B)
	end)
	return true
end

handlers.summon = function(c)
	local s = c.s
	local now = Combat.now()
	local every = if s.shoots then s.shoots.every else 1.1
	-- `max` counts what is already standing, so planting a fourth replaces the first.
	while s.max and #c.ps.minions > 0 and #c.ps.minions + s.count > s.max do
		table.remove(c.ps.minions, 1)
	end
	for i = 1, s.count do
		table.insert(c.ps.minions, {
			untilT = now + s.duration,
			power = s.power * c.B,
			every = every + i * 0.13,
			next = now + i * 0.2,
			radius = (if s.shoots then s.shoots.range else 16) * STUDS,
			color = colorOf(s),
		})
	end
	Combat.fx("burst", { at = c.root.Position, color = colorOf(s), count = math.min(30, 8 * s.count) })
	return true
end

handlers.sanctum = function(c)
	local s = c.s
	local now = Combat.now()
	local radius = s.radius * STUDS
	c.ps.domain = {
		untilT = now + s.duration,
		centre = c.root.Position,
		radius = radius,
		power = s.power * c.B,
		tick = s.tick,
		next = now + 0.8,
		nature = s.nature,
		onHit = s.onHit,
		heal = s.heal or 0,
	}
	Combat.fx("domain", {
		at = c.root.Position,
		radius = radius,
		title = s.title or string.upper(s.name),
		color = s.color,
		edge = s.edge or 0xffffff,
		floor = s.floor or s.color,
		duration = s.duration,
	})
	return true
end

local Abilities = {}

local function sendCooldown(ps: Combat.PState, key: string, readyAt: number, duration: number)
	CooldownRemote:FireClient(ps.player, key, readyAt, duration)
end

--- Resolves a cast. `which` is a slot number (1-5), "ult", or a skill id
--- sent for a signature (E) action. Returns whether it went off.
function Abilities.cast(ps: Combat.PState, which: number | string, aim: Vector3): boolean
	local hum = Combat.humanoidOf(ps.player)
	local root = Combat.rootOf(ps.player)
	if not hum or not root or hum.Health <= 0 or not ps.style then
		return false
	end
	local now = Combat.now()
	local style = Styles[ps.style]
	local id: string?, ult: any = nil, nil
	if which == "ult" then
		ult = style.ultimate
		id = ult.skill
	elseif type(which) == "number" then
		id = ps.slots[which]
	elseif type(which) == "string" and Skills[which] then
		id = which
	end

	-- Cost and cooldown. An ultimate is priced and timed by its own entry.
	local buff = Combat.buffActive(ps)
	local key = if ult then "ult" else id
	if not key then
		return false
	end
	local readyAt = if ult then ps.ultReadyAt else (ps.cooldowns[key] or 0)
	if not style.noCd and readyAt > now then
		return false
	end
	local cost = if ult
		then ult.cost
		else Rules.castCost(Skills[id :: string], { buffCostMul = if buff then buff.costMul else 1 })
	if ps.se < cost then
		Combat.notice(
			ps.player,
			"Not enough Spirit Energy for " .. (if ult then ult.name else Skills[id :: string].name) .. "."
		)
		return false
	end
	local cd = if ult then (style.cdFlat or ult.cd) else Rules.cooldownFor(Skills[id :: string], style)

	-- An ascension has no technique behind it: you are simply better for a while.
	if ult and not id then
		ps.se -= cost
		ps.regenBlockedUntil = now + Config.SE_REGEN_DELAY
		ps.ultReadyAt = now + (cd or 0)
		sendCooldown(ps, "ult", ps.ultReadyAt, cd or 0)
		ps.buff = {
			untilT = now + ult.duration,
			dmgMul = 1.6,
			speedMul = 1.3,
			costMul = 0.5,
			regen = 10,
			leech = 0,
			aura = { radius = 5, power = 18, every = 0.6 },
			auraNext = 0,
			nature = "rift",
		}
		Combat.fx("aura", { player = ps.player, color = 0xffd54a, duration = ult.duration })
		Combat.fx("banner", { text = string.upper(ult.name), color = 0xffd54a })
		return true
	end

	local s = Skills[id :: string]
	local handler = handlers[s.type]
	if not handler then
		Combat.notice(ps.player, s.name .. " (" .. s.type .. ") is not in the Roblox build yet.")
		return false
	end

	local dir = if aim.Magnitude > 0.01 then aim.Unit else root.CFrame.LookVector
	local flat = dir * Vector3.new(1, 0, 1)
	flat = if flat.Magnitude > 0.01 then flat.Unit else root.CFrame.LookVector * Vector3.new(1, 0, 1)
	local ctx: Ctx = {
		ps = ps,
		s = s,
		id = id :: string,
		root = root,
		hum = hum,
		origin = root.Position + Vector3.new(0, 1.5, 0),
		dir = dir,
		flat = flat.Unit,
		B = 1,
	}

	ps.se -= cost
	ps.regenBlockedUntil = now + Config.SE_REGEN_DELAY
	if handler(ctx) == false then
		-- Nothing to aim at: the energy comes back and nothing locks.
		ps.se += cost
		Combat.notice(ps.player, "Nothing in reach for " .. s.name .. ".")
		return false
	end
	if cd then
		if ult then
			ps.ultReadyAt = now + cd
		else
			ps.cooldowns[key] = now + cd
		end
		sendCooldown(ps, key, now + cd, cd)
	end
	if s.title and s.type ~= "sanctum" then
		Combat.fx("banner", { text = s.title, color = colorOf(s) })
	end
	-- Echo: whatever you just did happens again, softer.
	if now < ps.echoUntil and s.type ~= "echo" then
		ctx.B = ps.echoMul
		task.delay(0.4, function()
			if alive(ctx) then
				handler(ctx)
			end
		end)
	end
	Combat.publish(ps)
	return true
end

return Abilities
