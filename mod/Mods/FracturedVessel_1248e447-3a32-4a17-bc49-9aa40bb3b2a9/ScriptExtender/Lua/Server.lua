FV = {}
FV.debug = false

-- madness spells don't trigger Fractured Focus. matched on the root spell so upcasts count too
local MADNESS = {
    Target_DissonantWhispers = true,
    Target_CrownOfMadness = true,
    Target_FV_JaggedCrown = true,
    Target_Confusion = true,
    Target_FV_EnemiesAbound = true,
    Target_SynapticStatic = true,
    Target_IrresistibleDance = true,
    Target_Apo_PowerWordPain = true,
    Target_Feeblemind = true,
    Target_Apo_Weird = true,
}

local SAVES = { Strength = true, Dexterity = true, Constitution = true, Intelligence = true, Wisdom = true, Charisma = true }

local function log(...)
    if FV.debug then print("[FracturedVessel]", ...) end
end

local function has(guid, status)
    return Osi.HasActiveStatus(guid, status) == 1
end

local function rootSpell(name)
    local stat = Ext.Stats.Get(name)
    if stat and stat.RootSpellID and stat.RootSpellID ~= "" then return stat.RootSpellID, stat end
    return name, stat
end

local function isSpell(stat)
    return stat and table.concat(stat.SpellFlags or {}, ";"):find("IsSpell") ~= nil
end

local function short(guid)
    return guid:sub(-36)
end

-- who applied a status, via the status entity
local function statusCause(guid, id)
    for se, name in pairs(Ext.Entity.Get(guid).StatusContainer.Statuses) do
        if name == id then
            local cause = se.StatusCause.Cause
            return cause and cause.Uuid and cause.Uuid.EntityUuid
        end
    end
end

local function intMod(guid)
    return Ext.Entity.Get(guid).Stats.AbilityModifiers[5]
end

local reactionRes
local function reactionId()
    if not reactionRes then
        for _, id in pairs(Ext.StaticData.GetAll("ActionResource")) do
            if Ext.StaticData.Get(id, "ActionResource").Name == "ReactionActionPoint" then reactionRes = id break end
        end
    end
    return reactionRes
end

local function enemiesNear(guid, x, y, z, radius)
    local found = {}
    for _, ent in pairs(Ext.Entity.GetEntitiesAroundPosition({x, y, z}, radius, true, true)) do
        local other = ent.Uuid and ent.Uuid.EntityUuid
        if other and other ~= guid and ent.IsCharacter and Osi.IsDead(other) == 0 and Osi.IsEnemy(guid, other) == 1 then
            local ox, oy, oz = Osi.GetPosition(other)
            local d = math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2 + (oz - z) ^ 2)
            table.insert(found, { guid = other, dist = d })
        end
    end
    table.sort(found, function(a, b) return a.dist < b.dist end)
    return found
end

-- Reactions on her own blood ask like vanilla ones do. Lua spots the moment and puts a marker on the
-- wizard, an OnStatusApplied interrupt asks about it, and a yes comes back as a _GO status. The game
-- drops an open prompt once its condition fails, so the marker stays until she answers. Her next
-- cast clears one she said no to
local function offer(guid, marker)
    Osi.ApplyStatus(guid, marker, 5, 1, guid)
end

-- Sympathetic Agony
local agonyFor = {}
local agonyPending = {}

-- real hits ask through their own OnCastHit interrupt, so they only leave the numbers for the yes.
-- her own blood isn't a hit and goes through the marker
local function agony(guid, taken, from, hit)
    if taken <= 0 or not has(guid, "FV_DELIRIUM") then return end
    if Osi.HasPassive(guid, "FV_SympatheticAgony") ~= 1 then return end
    local ent = Ext.Entity.Get(guid)
    local res = ent.ActionResources.Resources[reactionId()]
    if not hit and (not res or res[1].Amount < 1) then return end

    local target
    if from and from ~= guid and Osi.IsDead(from) == 0 and Osi.IsEnemy(guid, from) == 1 and Osi.GetDistanceTo(guid, from) <= 9 then
        target = from
    else
        local x, y, z = Osi.GetPosition(guid)
        local near = enemiesNear(guid, x, y, z, 9)
        target = near[1] and near[1].guid
    end
    if not target then return end

    -- the reaction itself costs the reaction point
    agonyPending[short(guid)] = { target = target, taken = taken }
    log("agony offered", taken, "->", target)
    if not hit then offer(guid, "FV_AGONY_CHANCE") end
end

-- self-damage from our features: temp hp first, ignores resistance, no concentration check.
-- only goes through the real damage pipeline when it would drop you, so downing still works
local function selfHurt(guid, amount)
    -- shows up in the combat log, otherwise the hp loss looks like it came from nowhere
    Osi.ApplyStatus(guid, "FV_BLOOD_PRICE", 0, 1, guid)
    local ent = Ext.Entity.Get(guid)
    local hp = ent.Health
    local total = amount
    local fromTemp = math.min(hp.TemporaryHp, amount)
    hp.TemporaryHp = hp.TemporaryHp - fromTemp
    amount = amount - fromTemp
    if amount > 0 and hp.Hp > amount then
        hp.Hp = hp.Hp - amount
        amount = 0
    end
    ent:Replicate("Health")
    if amount > 0 then
        -- doubled since Scarred Psyche halves it
        Osi.ApplyDamage(guid, amount * 2, "Psychic", guid)
    else
        agony(guid, total)
    end
end

local function heal(guid, amount)
    if amount <= 0 then return end
    local ent = Ext.Entity.Get(guid)
    local hp = ent.Health
    if hp.Hp <= 0 then return end
    hp.Hp = math.min(hp.MaxHp, hp.Hp + amount)
    ent:Replicate("Health")
end

local function cantripDice(guid)
    local lvl = Ext.Entity.Get(guid).EocLevel.Level
    return lvl >= 17 and 4 or lvl >= 11 and 3 or lvl >= 5 and 2 or 1
end

-- every damage roll in the tooltip that can still grow, e.g. DealDamage(1d4,Fire);DealDamage(2d6,Cold)
-- -> {n=1, die=4, kind="Fire"}, {n=2, die=6, kind="Cold"}. (8d6)/2 on the fail side doesn't match, on purpose
local function spellDice(str, guid)
    local list = {}
    for n, die, kind in str:gmatch("DealDamage%((%d+)d(%d+)[^,]*,%s*(%a+)") do
        list[#list + 1] = { n = tonumber(n), die = tonumber(die), kind = kind }
    end
    for die, kind in str:gmatch("DealDamage%(LevelMapValue%(D(%d+)Cantrip%)[^,]*,%s*(%a+)") do
        list[#list + 1] = { n = cantripDice(guid), die = tonumber(die), kind = kind }
    end
    local growing = {}
    for _, d in ipairs(list) do
        if d.die < 12 then growing[#growing + 1] = d end
    end
    return growing
end

-- dice of one hit per damage type, from the spell's DealDamage functors. fewer than the tooltip
-- means the dice are split over several hits (scorching ray, magic missile)
local function hitDice(stat, guid)
    local per = {}
    for _, field in ipairs({"SpellSuccess", "SpellProperties"}) do
        for _, block in pairs(stat[field] or {}) do
            for _, f in pairs(block.Functors or {}) do
                if tostring(f.TypeId) == "DealDamage" and f.Damage then
                    local code = f.Damage.Code or ""
                    local n = tonumber(code:match("^(%d+)d%d+")) or (code:match("Cantrip") and cantripDice(guid))
                    local kind = tostring(f.DamageType)
                    if n and not per[kind] then per[kind] = n end
                end
            end
        end
    end
    return per
end

-- per cast. one roll shared by every target (fireball), or per hit when the spell splits its dice
-- over several hits (scorching ray, magic missile)
local casts = {}

-- the hit's own SpellId is empty for spells, so remember what each story action was
local storySpell = {}

-- blood per die for going up 1, 2, 3 or 4 sizes: 2, then 3, 4 and 5 more
local STEP_COST = { 2, 5, 9, 14 }

-- rerolls count dice at the bigger size, returns the difference. 12s explode at level 14
local function upgrade(c, part, count)
    local bonus = 0
    for _ = 1, count do
        local roll = Ext.Math.Random(1, part.to)
        bonus = bonus + roll - Ext.Math.Random(1, part.die)
        if roll == 12 and c.overdrive then
            bonus = bonus + Ext.Math.Random(1, 12)
            c.exploded = c.exploded + 1
        end
    end
    return bonus
end

-- every damage roll of the spell goes up by what was picked for its die size. a spell with d4s and
-- d6s asks once for each, so ice storm's d8s and d6s can go up different amounts
local function newCast(guid, stat, steps)
    local c = { blood = 0, exploded = 0, steps = 0, parts = {} }
    c.overdrive = Osi.HasPassive(guid, "FV_Apotheosis") == 1
    local perHit = hitDice(stat, guid)
    for _, d in ipairs(spellDice(stat.TooltipDamageList or "", guid)) do
        local k = steps[d.die]
        if k then
            local part = { die = d.die, to = d.die + 2 * k, kind = d.kind, cost = STEP_COST[k] }
            local hn = perHit[d.kind] or d.n
            if d.n > hn then
                part.perHit = hn
            else
                -- one roll for every target (fireball), paid the first time it lands
                part.shared = upgrade(c, part, d.n)
                part.dice = d.n
            end
            c.parts[#c.parts + 1] = part
            c.steps = math.max(c.steps, k)
        end
    end
    -- self-damage goes in once the whole cast has landed
    Ext.Timer.WaitFor(1500, function()
        if c.blood > 0 then
            Osi.ApplyStatus(guid, "FV_ARCANA_SURGE_" .. c.steps, 0, 1, guid)
            selfHurt(guid, c.blood)
        end
        if c.exploded > 0 then heal(guid, c.exploded * intMod(guid)) end
    end)
    return c
end

-- a yes on the Blood-Fueled Arcana reaction counts for the next cast that hits
local arcanaArmed = {}

Ext.Events.BeforeDealDamage:Subscribe(function(e)
    local hit = e.Hit
    local caster = hit.Inflicter
    if not caster or not caster.Uuid then return end
    local guid = caster.Uuid.EntityUuid
    if not has(guid, "FV_DELIRIUM") then return end
    -- when a reaction prompt pauses the cast, the damage can land before UsingSpell does
    local spell = storySpell[hit.StoryActionId] or (hit.SpellId ~= "" and hit.SpellId or nil)
    if not spell then return end
    local stat = Ext.Stats.Get(spell)
    if not isSpell(stat) then return end
    if hit.TotalDamageDone <= 0 then return end
    -- burning ground and status ticks share the story id, those aren't the spell's dice
    for _, flag in pairs(hit.EffectFlags) do
        if flag == "Calculated" or flag == "Surface" or flag == "Status" then return end
    end

    local key = tostring(hit.SpellCastGuid)
    local c = casts[key]
    if not c then
        -- a clicked answer lands in the same moment as the damage, before StatusApplied reaches
        -- Lua, so look at the status itself too
        local armed = arcanaArmed[guid]
        local steps = armed and Ext.Utils.MonotonicTime() - armed.at <= 8000 and armed.steps or {}
        local any = next(steps) ~= nil
        for _, d in ipairs({ 4, 6, 8, 10 }) do
            for k = (12 - d) // 2, 1, -1 do
                local go = "FV_ARCANA_GO_" .. d .. "_" .. k
                if has(guid, go) then
                    steps[d] = math.max(steps[d] or 0, k)
                    any = true
                    Osi.RemoveStatus(guid, go)
                end
            end
        end
        if not any then return end
        arcanaArmed[guid] = nil
        c = newCast(guid, stat, steps)
        casts[key] = c
        Ext.Timer.WaitFor(10000, function() casts[key] = nil end)
    end
    -- the hit is what lands on the target, the attack only keeps the running total. a type that
    -- didn't land (immune, or a rider that didn't trigger) isn't paid for
    for _, part in ipairs(c.parts) do
        local entry
        for _, d in pairs(hit.DamageList) do
            if tostring(d.DamageType) == part.kind then entry = d break end
        end
        if entry then
            local bonus = part.shared
            if bonus then
                if not part.paid then
                    part.paid = true
                    c.blood = c.blood + part.cost * part.dice
                end
            else
                c.blood = c.blood + part.cost * part.perHit
                bonus = upgrade(c, part, part.perHit)
            end
            local before = entry.Amount
            entry.Amount = math.max(0, before + bonus)
            local added = entry.Amount - before
            hit.TotalDamageDone = hit.TotalDamageDone + added
            for _, d in pairs(e.Attack.DamageList) do
                if tostring(d.DamageType) == part.kind then d.Amount = d.Amount + added break end
            end
            e.Attack.TotalDamageDone = e.Attack.TotalDamageDone + added
            log(spell, part.kind, before, "->", entry.Amount)
        end
    end
end)

-- Psychic Pressure: the spell it was used on is safe from Fractured Focus
local pressured = {}
local pressureCast = {}

local function canPressure(caster, spell)
    if not has(caster, "FV_DELIRIUM") or has(caster, "FV_PRESSURE_SPENT") then return end
    if Osi.HasPassive(caster, "FV_PsychicPressure") ~= 1 or pressureCast[caster] then return end
    local stat = Ext.Stats.Get(spell)
    if not isSpell(stat) or not SAVES[stat.TooltipAttackSave or ""] then return end
    return stat.SpellSchool == "Enchantment" or (stat.TooltipDamageList or ""):find("Psychic")
end

local function pressure(caster, target, spell, story)
    pressureCast[caster] = { target = target, story = story }
    pressured[caster] = rootSpell(spell)
    Osi.ApplyStatus(caster, "FV_PRESSURE_SPENT", 6, 1, caster)
    Osi.ApplyStatus(target, "FV_PSYCHIC_PRESSURE", -1, 1, caster)
    log("pressure", spell, "on", target)
    Ext.Timer.WaitFor(800, function() selfHurt(caster, 4) end)
    -- in case CastedSpell never comes (cancelled cast)
    Ext.Timer.WaitFor(15000, function()
        if pressureCast[caster] and pressureCast[caster].story == story then
            pressureCast[caster] = nil
            Osi.RemoveStatus(target, "FV_PSYCHIC_PRESSURE")
        end
    end)
end

-- the Blood-Fueled Arcana reaction only asks with this marker on. it goes on while she aims,
-- since the reaction is checked as the cast starts, too early for anything done in UsingSpell
local function arcanaMarker(caster, spell)
    -- markers for each size the spell's dice can go up to, named by the die so the prompt can say
    -- "d6 to d10". a d8 spell gets d8 to d10 and d8 to d12. ice storm has d8s and d6s, so it
    -- gets both sets and she's asked once per size
    local present = {}
    if has(caster, "FV_DELIRIUM") and Osi.HasPassive(caster, "FV_BloodFueledArcana") == 1 then
        local stat = Ext.Stats.Get(spell)
        local tip = isSpell(stat) and stat.TooltipDamageList or ""
        local dice = spellDice(tip, caster)
        if #dice > 0 then
            -- her client rewrites the prompt so it says "8 dice for 40 HP" and what the spell
            -- averages before and after. split over several attack rolls (scorching ray) only pays
            -- for the hits, so it's "up to". magic missile splits too but never misses
            local perHit = hitDice(stat, caster)
            local attack = (stat.TooltipAttackSave or ""):find("Attack") ~= nil
            local parts = {}
            for _, d in ipairs(dice) do
                present[d.die] = true
                parts[#parts + 1] = { die = d.die, dice = d.n, split = attack and d.n > (perHit[d.kind] or d.n) }
            end
            -- lowest and highest roll of everything the tooltip deals, d12s and flat bonuses too
            local lo, hi = 0, 0
            for expr in tip:gmatch("DealDamage%(([^,]*),") do
                local n, die = expr:match("^(%d+)d(%d+)")
                if not n then
                    die = expr:match("D(%d+)Cantrip")
                    n = die and cantripDice(caster)
                end
                if n then
                    lo = lo + tonumber(n)
                    hi = hi + tonumber(n) * tonumber(die)
                end
                local flat = 0
                for add in expr:gmatch("%+%s*(%d+)") do flat = flat + tonumber(add) end
                if expr:find("SpellcastingAbilityModifier") then flat = flat + intMod(caster) end
                lo, hi = lo + flat, hi + flat
            end
            Ext.Net.PostMessageToClient(caster, "FV_ArcanaDice", Ext.Json.Stringify({ parts = parts, lo = lo, hi = hi,
                explode = Osi.HasPassive(caster, "FV_Apotheosis") == 1 }))
        end
    end
    for _, d in ipairs({ 4, 6, 8, 10 }) do
        for k = 1, (12 - d) // 2 do
            if present[d] then
                Osi.ApplyStatus(caster, "FV_ARCANA_OK_" .. d .. "_" .. k, -1, 1, caster)
            else
                Osi.RemoveStatus(caster, "FV_ARCANA_OK_" .. d .. "_" .. k)
            end
        end
    end
end

Ext.Osiris.RegisterListener("StartedPreviewingSpell", 4, "after", function(caster, spell)
    arcanaMarker(caster, spell)
end)

Ext.Osiris.RegisterListener("UsingSpell", 5, "after", function(caster, spell, _, _, story)
    storySpell[story] = spell
    Osi.RemoveStatus(caster, "FV_AGONY_CHANCE")
    Ext.Timer.WaitFor(10000, function() storySpell[story] = nil end)

    if rootSpell(spell) == "Target_FV_JaggedCrown" then
        Ext.Timer.WaitFor(800, function() selfHurt(caster, 4) end)
    end
end)

-- the yes and the cast's target can come in either order, whichever is second does it. the windows
-- are long because the cast waits while she reads the reaction prompt
local lastCast = {}
local pressureArmed = {}

local function tryPressure(caster)
    local c = lastCast[short(caster)]
    if not c or Ext.Utils.MonotonicTime() - c.at > 30000 or not canPressure(caster, c.spell) then return false end
    lastCast[short(caster)], pressureArmed[short(caster)] = nil, nil
    pressure(caster, c.target, c.spell, c.story)
    return true
end

local function castFor(caster, target, spell, story)
    lastCast[short(caster)] = { target = target, spell = spell, story = story, at = Ext.Utils.MonotonicTime() }
    local armed = pressureArmed[short(caster)]
    if armed and Ext.Utils.MonotonicTime() - armed < 30000 then tryPressure(caster) end
end

Ext.Osiris.RegisterListener("UsingSpellOnTarget", 6, "after", function(caster, target, spell, _, _, story)
    castFor(caster, target, spell, story)
end)

Ext.Osiris.RegisterListener("UsingSpellAtPosition", 8, "after", function(caster, x, y, z, spell, _, _, story)
    local near = enemiesNear(caster, x, y, z, 6)
    if near[1] then castFor(caster, near[1].guid, spell, story) end
end)

Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(caster, _, _, _, story)
    local p = pressureCast[caster]
    if not p or p.story ~= story then return end
    Ext.Timer.WaitFor(1500, function()
        Osi.RemoveStatus(p.target, "FV_PSYCHIC_PRESSURE")
        if pressureCast[caster] == p then pressureCast[caster] = nil end
    end)
end)

Ext.Osiris.RegisterListener("TurnEnded", 1, "after", function(char)
    if not has(char, "FV_DELIRIUM") then return end
    local conc = Ext.Entity.Get(char).Concentration
    local spell = conc and conc.SpellId and conc.SpellId.Prototype
    if not spell or spell == "" then return end
    local root, stat = rootSpell(spell)
    if MADNESS[root] or pressured[char] == root or not stat then return end
    local lvl = stat.PowerLevel and stat.PowerLevel > 0 and stat.PowerLevel or stat.Level
    if lvl < 1 then return end
    log("fractured focus", spell, "DC", 10 + lvl)
    Osi.ApplyStatus(char, "FV_FRACTURED_FOCUS_" .. math.min(lvl, 9), 0, 1, char)
end)

-- damage from anything else. one hit can come in as several damage types, so add them up first
local incoming = {}
Ext.Osiris.RegisterListener("AttackedBy", 7, "after", function(defender, owner, attacker, _, amount)
    if amount <= 0 or not has(defender, "FV_DELIRIUM") then return end
    -- our own self-damage already went through agony in selfHurt
    if owner == defender or attacker == defender then return end
    local hit = incoming[defender]
    if hit then
        hit.total = hit.total + amount
        return
    end
    incoming[defender] = { total = amount, from = owner ~= "NULL_00000000-0000-0000-0000-000000000000" and owner or attacker }
    Ext.Timer.WaitFor(300, function()
        local h = incoming[defender]
        incoming[defender] = nil
        agony(defender, h.total, h.from, true)
    end)
end)

local preyOf = {}

-- no prompt for this one, a downed character can't answer a reaction
local fracturedBy

local function finalFracture(guid, downed)
    if Osi.HasPassive(guid, "FV_FinalFracture") ~= 1 or has(guid, "FV_FINAL_FRACTURE_USED") then return end
    Osi.ApplyStatus(guid, "FV_FINAL_FRACTURE_USED", -1, 1, guid)
    -- the death save failure lives on the downed status itself
    Ext.Timer.WaitFor(200, function()
        for _, st in pairs(Ext.Entity.Get(guid).ServerCharacter.Character.StatusManager.Statuses) do
            if st.StatusId == downed then st.DamageFailures = st.DamageFailures + 1 end
        end
    end)
    fracturedBy = guid
    Osi.ApplyStatus(guid, "FV_FRACTURE_PULSE", 0, 1, guid)
    local x, y, z = Osi.GetPosition(guid)
    for _, e in ipairs(enemiesNear(guid, x, y, z, 6)) do
        Osi.ApplyStatus(e.guid, "FV_FINAL_FRACTURE_ROLL", 0, 1, guid)
    end
    log("final fracture")
end

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, status, cause)
    if status == "FV_MADNESS_PREY" and cause then
        preyOf[short(cause)] = short(target)
        return
    end
    if status == "FV_AGONY_GO" then
        -- a yes on a hit can come before AttackedBy has added the hit up, so give it a moment
        local tries = 0
        local function go()
            local a = agonyPending[short(target)]
            if not a and tries < 8 then
                tries = tries + 1
                Ext.Timer.WaitFor(250, go)
                return
            end
            agonyPending[short(target)] = nil
            if a and Osi.IsDead(a.target) == 0 then
                agonyFor[short(a.target)] = { src = target, taken = a.taken }
                log("agony", a.taken, "->", a.target)
                Osi.ApplyStatus(a.target, "FV_AGONY_ROLL", 0, 1, target)
            end
        end
        go()
        return
    end
    -- the terror is easy to miss when they only cower until their own turn, so they bolt right away
    if status == "FV_SHATTERED_TERROR" and fracturedBy then
        local x, _, z = Osi.GetPosition(fracturedBy)
        local tx, ty, tz = Osi.GetPosition(target)
        local dx, dz = tx - x, tz - z
        local len = math.max(math.sqrt(dx * dx + dz * dz), 0.1)
        Osi.CharacterMoveToPosition(target, x + dx / len * 9, ty, z + dz / len * 9, "Sprint", "", 1)
        return
    end
    local die, steps = status:match("^FV_ARCANA_GO_(%d+)_(%d)$")
    if die then
        -- one entry per die size. with more than one set to always, the biggest one wins
        local now, prev = Ext.Utils.MonotonicTime(), arcanaArmed[short(target)]
        local picked = prev and now - prev.at < 8000 and prev.steps or {}
        die, steps = tonumber(die), tonumber(steps)
        picked[die] = math.max(picked[die] or 0, steps)
        arcanaArmed[short(target)] = { at = now, steps = picked }
        return
    end
    if status == "FV_PRESSURE_GO" then
        if not tryPressure(target) then pressureArmed[short(target)] = Ext.Utils.MonotonicTime() end
        return
    end

    if status == "FV_AGONY_HIT" then
        local a = agonyFor[short(target)]
        agonyFor[short(target)] = nil
        if a then
            local dmg = math.max(Ext.Math.Random(1, 12), a.taken // 2)
            Osi.ApplyDamage(target, dmg, "Psychic", a.src)
        end
        return
    end
    if status == "FV_DELIRIUM" or not has(target, "FV_DELIRIUM") then return end
    -- SG_Incapacitated misses stun and sleep, the status type doesn't
    local stat = Ext.Stats.Get(status)
    if stat and (stat.StatusType == "INCAPACITATED" or stat.StatusType == "DOWNED") then
        if stat.StatusType == "DOWNED" then finalFracture(target, status) end
        Osi.RemoveStatus(target, "FV_DELIRIUM")
    end
end)

-- Point the Madness. the madness AI ignores the preferred-target tag, so the crowned creature
-- gets told to attack the marked one at the start of its turn

Ext.Osiris.RegisterListener("TurnStarted", 1, "after", function(char)
    if not has(char, "FV_JAGGED_CROWN") then return end
    local caster = statusCause(char, "FV_JAGGED_CROWN")
    local prey = caster and preyOf[caster]
    if not prey or prey == short(char) or not has(prey, "FV_MADNESS_PREY") or Osi.IsDead(prey) == 1 then return end
    log("crowned", char, "goes after", prey)
    Ext.Timer.WaitFor(500, function()
        Osi.PurgeOsirisQueue(char)
        Osi.UseSpell(char, "Target_MainHandAttack", prey)
    end)
end)

Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function(target, status)
    if status == "FV_DELIRIUM" then pressured[target] = nil end
end)

Ext.Osiris.RegisterListener("LongRestFinished", 0, "after", function()
    for _, row in pairs(Osi.DB_Players:Get(nil)) do
        Osi.RemoveStatus(row[1], "FV_FINAL_FRACTURE_USED")
    end
end)

-- characters made on 1.0.0 got the boosts inside the visible passives, the progression won't hand out the split ones
-- 1.2 turned three toggles into reactions (Final Fracture just happens now), same deal for characters
-- that got the toggles
local SPLIT = { FV_UnboundDelirium = "FV_UnboundDeliriumBoosts", FV_ScarredPsyche = "FV_ScarredPsycheBoosts",
    FV_BloodFueledArcana = "FV_BloodFueledArcanaBoosts",
    FV_PsychicPressure = "FV_PsychicPressureBoosts", FV_SympatheticAgony = "FV_SympatheticAgonyBoosts" }
local OLD_TOGGLES = { "FV_PRESSURE_ON", "FV_AGONY_ON", "FV_FINAL_FRACTURE_OFF", "FV_BLOOD_ARCANA_ON" }

local SUBCLASS = "4266f878-251f-4911-9665-d05ba4d1c691"
local FIRST_PASSIVES = { "FV_UnboundDelirium", "FV_UnboundDeliriumBoosts", "FV_BloodFueledArcana",
    "FV_BloodFueledArcanaBoosts", "FV_ScarredPsyche", "FV_ScarredPsycheBoosts" }

-- picked the subclass at wizard 2 without AIO before 1.2.5, when it gave nothing until 3,
-- and the first features have since moved to 2. Hand them over
local function catchUp(uuid)
    if Osi.HasPassive(uuid, "FV_UnboundDelirium") == 1 then return end
    local classes = Ext.Entity.Get(uuid).Classes
    if not classes then return end
    for _, c in ipairs(classes.Classes) do
        if tostring(c.SubClassUUID) == SUBCLASS and c.Level >= FV_SubclassLevel() then
            for _, p in ipairs(FIRST_PASSIVES) do Osi.AddPassive(uuid, p) end
            for _, s in ipairs({ "Target_MindSliver", "Target_DissonantWhispers", "Target_CrownOfMadness" }) do
                Osi.AddSpell(uuid, s, 0, 1)
            end
            Osi.AddBoosts(uuid, "ActionResource(FV_Delirium,2,0)", "", "")
            return
        end
    end
end

local function patchOld()
    for _, row in pairs(Osi.DB_Players:Get(nil)) do
        catchUp(row[1])
        for visible, hidden in pairs(SPLIT) do
            if Osi.HasPassive(row[1], visible) == 1 and Osi.HasPassive(row[1], hidden) == 0 then
                Osi.AddPassive(row[1], hidden)
            end
        end
        for _, s in ipairs(OLD_TOGGLES) do
            if has(row[1], s) then Osi.RemoveStatus(row[1], s) end
        end
    end
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function() patchOld() end)
Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function() patchOld() end)
Ext.Osiris.RegisterListener("LeveledUp", 1, "after", function() patchOld() end)
