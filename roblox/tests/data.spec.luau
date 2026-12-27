--!strict
-- The exported data holds together: every reference resolves, and every
-- technique a character can use is one the Roblox build knows how to cast.

local H = require("./harness")
local Skills = require("../src/shared/Data/Skills")
local Styles = require("../src/shared/Data/Styles")
local Enemies = require("../src/shared/Data/Enemies")
local Characters = require("../src/shared/Data/Characters")
local Maps = require("../src/shared/Data/Maps")
local RulesData = require("../src/shared/Data/Rules")
local Signature = require("../src/shared/Signature")

-- Keep in step with the handlers table in src/server/Abilities.luau.
local PORTED = {
	shot = true,
	melee = true,
	cone = true,
	dash = true,
	slam = true,
	nova = true,
	beam = true,
	sweep = true,
	zone = true,
	rain = true,
	spikes = true,
	chain = true,
	yank = true,
	teleport = true,
	buff = true,
	heal = true,
	shield = true,
	evade = true,
	freeze = true,
	rewind = true,
	orbit = true,
	mark = true,
	lift = true,
	echo = true,
	beat = true,
	rose = true,
	summon = true,
	sanctum = true,
}

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

print("Data")

H.test("the whole roster came across", function()
	H.eq(count(Styles), 20, "characters")
	H.eq(count(Skills), 145, "techniques")
	H.eq(count(Enemies), 42, "enemies")
	H.eq(count(Maps), 9, "worlds")
	H.eq(#RulesData.BOSS_IDS, 11, "ten keepers' fights, and the pair is two")
end)

H.test("every technique a character carries exists", function()
	local missing = {}
	for id, st in Styles do
		for _, k in st.pool do
			if not Skills[k] then
				table.insert(missing, id .. "/" .. k)
			end
		end
		for _, k in st.slots do
			if not Skills[k] then
				table.insert(missing, id .. "/" .. k)
			end
		end
		local u = st.ultimate
		if u.skill and not Skills[u.skill] then
			table.insert(missing, id .. "/ult:" .. u.skill)
		end
		if not u.skill and u.kind ~= "ascension" then
			table.insert(missing, id .. "/ult has neither a skill nor a known kind")
		end
	end
	H.eq(table.concat(missing, ", "), "", "missing")
end)

H.test("every character has a look and a world", function()
	for id in Styles do
		assert(Characters[id], "no look for " .. id)
		assert(RulesData.WORLD_OF[id], "no world for " .. id)
	end
end)

H.test("every wave and every drop resolves", function()
	for mapId, m in Maps do
		for _, w in m.waves do
			for _, e in w do
				assert(Enemies[e], mapId .. " spawns unknown enemy " .. e)
			end
		end
		for _, e in m.filler or {} do
			assert(Enemies[e], mapId .. " filler " .. e)
		end
	end
	for id, t in Enemies do
		assert(t.drops == nil or Skills[t.drops], id .. " drops unknown " .. tostring(t.drops))
		assert(RulesData.NATURE[t.nature], id .. " has unknown nature " .. tostring(t.nature))
	end
end)

H.test("every technique type has a handler", function()
	local unknown = {}
	for id, s in Skills do
		if not PORTED[s.type] then
			table.insert(unknown, id .. ":" .. s.type)
		end
	end
	H.eq(table.concat(unknown, ", "), "", "unhandled types")
end)

H.test("every world ends its waves with its keeper", function()
	for id, m in Maps do
		for _, k in m.keeper do
			assert(Enemies[k] and Enemies[k].boss, id .. " has no keeper called " .. k)
			assert(table.find(m.waves[#m.waves - 1], k), id .. " never sends " .. k)
		end
	end
end)

H.test("everyone has something on E", function()
	for id in Styles do
		local e = RulesData.E_ACTION[id]
		assert(e == "swing" or e == "fly" or Signature[id], id .. " has nothing on E")
	end
end)

H.test("signature casts name real techniques in that character's pool", function()
	for style, skill in Signature do
		assert(Styles[style], "signature for unknown style " .. style)
		assert(Skills[skill], "signature casts unknown " .. skill)
	end
end)

return H
