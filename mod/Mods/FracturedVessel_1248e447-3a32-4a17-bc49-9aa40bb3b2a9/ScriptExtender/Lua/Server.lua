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

local function hasStatus(charGuid, status)
    return Osi.HasActiveStatus(charGuid, status) == 1
end

local function rootSpell(spellName)
    local statEntry = Ext.Stats.Get(spellName)
    if statEntry and statEntry.RootSpellID and statEntry.RootSpellID ~= "" then return statEntry.RootSpellID, statEntry end
    return spellName, statEntry
end

local function isSpell(statEntry)
    return statEntry and table.concat(statEntry.SpellFlags or {}, ";"):find("IsSpell") ~= nil
end

local function shortGuid(guid)
    return guid:sub(-36)
end

-- who applied a status, via the status entity
local function statusCause(charGuid, statusId)
    for statusEntity, statusName in pairs(Ext.Entity.Get(charGuid).StatusContainer.Statuses) do
        if statusName == statusId then
            local cause = statusEntity.StatusCause.Cause
            return cause and cause.Uuid and cause.Uuid.EntityUuid
        end
    end
end

local function intModifier(charGuid)
    return Ext.Entity.Get(charGuid).Stats.AbilityModifiers[5]
end

local reactionRes
local function reactionId()
    if not reactionRes then
        for _, resourceId in pairs(Ext.StaticData.GetAll("ActionResource")) do
            if Ext.StaticData.Get(resourceId, "ActionResource").Name == "ReactionActionPoint" then reactionRes = resourceId break end
        end
    end
    return reactionRes
end

local function enemiesNear(charGuid, x, y, z, radius)
    local enemies = {}
    for _, entity in pairs(Ext.Entity.GetEntitiesAroundPosition({x, y, z}, radius, true, true)) do
        local otherGuid = entity.Uuid and entity.Uuid.EntityUuid
        if otherGuid and otherGuid ~= charGuid and entity.IsCharacter and Osi.IsDead(otherGuid) == 0 and Osi.IsEnemy(charGuid, otherGuid) == 1 then
            local ox, oy, oz = Osi.GetPosition(otherGuid)
            local distance = math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2 + (oz - z) ^ 2)
            table.insert(enemies, { guid = otherGuid, dist = distance })
        end
    end
    table.sort(enemies, function(first, second) return first.dist < second.dist end)
    return enemies
end

-- Reactions on her own blood ask like vanilla ones do. Lua spots the moment and puts a marker on the
-- wizard, an OnStatusApplied interrupt asks about it, and a yes comes back as a _GO status. The game
-- drops an open prompt once its condition fails, so the marker stays until she answers. Her next
-- cast clears one she said no to
local function offerMarker(charGuid, marker)
    Osi.ApplyStatus(charGuid, marker, 5, 1, charGuid)
end

-- Sympathetic Agony
local agonyFor = {}
-- her blood and real hits each have their own interrupt, so they're kept apart. a no doesn't tell Lua
-- anything, and those numbers would end up in the next yes. hits are per attacker
local agonyBlood = {}
local agonyHits = {}
local agonyAnswer = {}

-- real hits ask through their own OnCastHit interrupt, so they only leave the numbers for the yes.
-- her own blood isn't a hit and goes through the marker
local function offerAgony(charGuid, taken, fromGuid, hit)
    if taken <= 0 or not hasStatus(charGuid, "FV_DELIRIUM") then return end
    if Osi.HasPassive(charGuid, "FV_SympatheticAgony") ~= 1 then return end
    local entity = Ext.Entity.Get(charGuid)
    local reactions = entity.ActionResources.Resources[reactionId()]
    if not hit and (not reactions or reactions[1].Amount < 1) then return end

    local target
    if fromGuid and fromGuid ~= charGuid and Osi.IsDead(fromGuid) == 0 and Osi.IsEnemy(charGuid, fromGuid) == 1 and Osi.GetDistanceTo(charGuid, fromGuid) <= 9 then
        target = fromGuid
    else
        local x, y, z = Osi.GetPosition(charGuid)
        local enemies = enemiesNear(charGuid, x, y, z, 9)
        target = enemies[1] and enemies[1].guid
    end
    if not target then return end

    -- the reaction itself costs the reaction point
    local wizard = shortGuid(charGuid)
    local offer = { target = target, taken = taken, at = Ext.Utils.MonotonicTime() }
    log("agony offered", taken, "->", target)
    if hit then
        offer.story = hit.story
        agonyHits[wizard] = agonyHits[wizard] or {}
        agonyHits[wizard][shortGuid(hit.attacker)] = offer
    else
        agonyBlood[wizard] = offer
        offerMarker(charGuid, "FV_AGONY_CHANCE")
    end
end

-- the used interrupt knows which prompt she said yes to and who was attacking
Ext.Entity.OnCreate("ServerInterruptUsed", function(entity)
    for interrupt, events in pairs(entity.ServerInterruptUsed.Interrupts) do
        local name = interrupt.InterruptData and tostring(interrupt.InterruptData.Interrupt) or ""
        if name == "Interrupt_FV_SympatheticAgonySelf" then
            for event in pairs(events) do agonyAnswer[event.Target.Uuid.EntityUuid] = { blood = true } end
        elseif name == "Interrupt_FV_SympatheticAgony" then
            for event in pairs(events) do
                local wizard, attacker = event.Target, event.Source
                if event.SwapSourceTarget then wizard, attacker = attacker, wizard end
                agonyAnswer[wizard.Uuid.EntityUuid] = { from = attacker.Uuid.EntityUuid }
            end
        end
    end
end)

local function answeredOffer(wizard, answer)
    if answer and answer.blood then return agonyBlood[wizard] end
    local hits = agonyHits[wizard] or {}
    if answer then return hits[answer.from] end
    -- no word on which prompt it was, the latest one is the best guess
    local latest = agonyBlood[wizard]
    for _, offer in pairs(hits) do
        if not latest or offer.at > latest.at then latest = offer end
    end
    return latest
end

-- self-damage from our features: temp hp first, ignores resistance, no concentration check.
-- only goes through the real damage pipeline when it would drop you, so downing still works
local function selfHurt(charGuid, amount)
    -- shows up in the combat log, otherwise the hp loss looks like it came from nowhere
    Osi.ApplyStatus(charGuid, "FV_BLOOD_PRICE", 0, 1, charGuid)
    local entity = Ext.Entity.Get(charGuid)
    local health = entity.Health
    local total = amount
    local fromTemp = math.min(health.TemporaryHp, amount)
    health.TemporaryHp = health.TemporaryHp - fromTemp
    amount = amount - fromTemp
    if amount > 0 and health.Hp > amount then
        health.Hp = health.Hp - amount
        amount = 0
    end
    entity:Replicate("Health")
    if amount > 0 then
        -- doubled since Scarred Psyche halves it
        Osi.ApplyDamage(charGuid, amount * 2, "Psychic", charGuid)
    else
        offerAgony(charGuid, total)
    end
end

local function healChar(charGuid, amount)
    if amount <= 0 then return end
    local entity = Ext.Entity.Get(charGuid)
    local health = entity.Health
    if health.Hp <= 0 then return end
    health.Hp = math.min(health.MaxHp, health.Hp + amount)
    entity:Replicate("Health")
end

local function cantripDice(charGuid)
    local level = Ext.Entity.Get(charGuid).EocLevel.Level
    return level >= 17 and 4 or level >= 11 and 3 or level >= 5 and 2 or 1
end

-- every damage roll in the tooltip that can still grow, e.g. DealDamage(1d4,Fire);DealDamage(2d6,Cold)
-- -> {n=1, die=4, kind="Fire"}, {n=2, die=6, kind="Cold"}. (8d6)/2 on the fail side doesn't match, on purpose
local function spellDice(tooltip, charGuid)
    local rolls = {}
    for diceCount, dieSize, damageType in tooltip:gmatch("DealDamage%((%d+)d(%d+)[^,]*,%s*(%a+)") do
        rolls[#rolls + 1] = { n = tonumber(diceCount), die = tonumber(dieSize), kind = damageType }
    end
    for dieSize, damageType in tooltip:gmatch("DealDamage%(LevelMapValue%(D(%d+)Cantrip%)[^,]*,%s*(%a+)") do
        rolls[#rolls + 1] = { n = cantripDice(charGuid), die = tonumber(dieSize), kind = damageType }
    end
    local growing = {}
    for _, roll in ipairs(rolls) do
        if roll.die < 12 then growing[#growing + 1] = roll end
    end
    return growing
end

-- dice of one hit per damage type, from the spell's DealDamage functors. fewer than the tooltip
-- means the dice are split over several hits (scorching ray, magic missile)
local function hitDice(statEntry, charGuid)
    local perKind = {}
    for _, field in ipairs({"SpellSuccess", "SpellProperties"}) do
        for _, block in pairs(statEntry[field] or {}) do
            for _, functor in pairs(block.Functors or {}) do
                if tostring(functor.TypeId) == "DealDamage" and functor.Damage then
                    local damageCode = functor.Damage.Code or ""
                    local diceCount = tonumber(damageCode:match("^(%d+)d%d+")) or (damageCode:match("Cantrip") and cantripDice(charGuid))
                    local damageType = tostring(functor.DamageType)
                    if diceCount and not perKind[damageType] then perKind[damageType] = diceCount end
                end
            end
        end
    end
    return perKind
end

-- per cast. one roll shared by every target (fireball), or per hit when the spell splits its dice
-- over several hits (scorching ray, magic missile)
local casts = {}

-- the hit's own SpellId is empty for spells, so remember what each story action was
local storySpell = {}

-- blood per die for going up 1, 2, 3 or 4 sizes: 2, then 3, 4 and 5 more
local STEP_COST = { 2, 5, 9, 14 }

-- rerolls count dice at the bigger size, returns the difference. 12s explode at level 14
local function rerollDice(cast, part, diceCount)
    local bonus = 0
    for _ = 1, diceCount do
        local roll = Ext.Math.Random(1, part.to)
        bonus = bonus + roll - Ext.Math.Random(1, part.die)
        if roll == 12 and cast.overdrive then
            bonus = bonus + Ext.Math.Random(1, 12)
            cast.exploded = cast.exploded + 1
        end
    end
    return bonus
end

-- every damage roll of the spell goes up by what was picked for its die size. a spell with d4s and
-- d6s asks once for each, so ice storm's d8s and d6s can go up different amounts
local function newCast(charGuid, statEntry, steps)
    local cast = { blood = 0, exploded = 0, steps = 0, parts = {} }
    cast.overdrive = Osi.HasPassive(charGuid, "FV_Apotheosis") == 1
    local perHit = hitDice(statEntry, charGuid)
    for _, roll in ipairs(spellDice(statEntry.TooltipDamageList or "", charGuid)) do
        local step = steps[roll.die]
        if step then
            local part = { die = roll.die, to = roll.die + 2 * step, kind = roll.kind, cost = STEP_COST[step] }
            local hitCount = perHit[roll.kind] or roll.n
            if roll.n > hitCount then
                part.perHit = hitCount
            else
                -- one roll for every target (fireball), paid the first time it lands
                part.shared = rerollDice(cast, part, roll.n)
                part.dice = roll.n
            end
            cast.parts[#cast.parts + 1] = part
            cast.steps = math.max(cast.steps, step)
        end
    end
    -- self-damage goes in once the whole cast has landed
    Ext.Timer.WaitFor(1500, function()
        if cast.blood > 0 then
            Osi.ApplyStatus(charGuid, "FV_ARCANA_SURGE_" .. cast.steps, 0, 1, charGuid)
            selfHurt(charGuid, cast.blood)
        end
        if cast.exploded > 0 then healChar(charGuid, cast.exploded * intModifier(charGuid)) end
    end)
    return cast
end

-- a yes on the Blood-Fueled Arcana reaction counts for the next cast that hits
local arcanaArmed = {}

Ext.Events.BeforeDealDamage:Subscribe(function(event)
    local hit = event.Hit
    local caster = hit.Inflicter
    if not caster or not caster.Uuid then return end
    local casterGuid = caster.Uuid.EntityUuid
    if not hasStatus(casterGuid, "FV_DELIRIUM") then return end
    -- when a reaction prompt pauses the cast, the damage can land before UsingSpell does
    local spellName = storySpell[hit.StoryActionId] or (hit.SpellId ~= "" and hit.SpellId or nil)
    if not spellName then return end
    local statEntry = Ext.Stats.Get(spellName)
    if not isSpell(statEntry) then return end
    if hit.TotalDamageDone <= 0 then return end
    -- burning ground and status ticks share the story id, those aren't the spell's dice
    for _, effectFlag in pairs(hit.EffectFlags) do
        if effectFlag == "Calculated" or effectFlag == "Surface" or effectFlag == "Status" then return end
    end

    local castKey = tostring(hit.SpellCastGuid)
    local cast = casts[castKey]
    if not cast then
        -- a clicked answer lands in the same moment as the damage, before StatusApplied reaches
        -- Lua, so look at the status itself too
        local armed = arcanaArmed[casterGuid]
        local steps = armed and Ext.Utils.MonotonicTime() - armed.at <= 8000 and armed.steps or {}
        local anyPicked = next(steps) ~= nil
        for _, dieSize in ipairs({ 4, 6, 8, 10 }) do
            for step = (12 - dieSize) // 2, 1, -1 do
                local goStatus = "FV_ARCANA_GO_" .. dieSize .. "_" .. step
                if hasStatus(casterGuid, goStatus) then
                    steps[dieSize] = math.max(steps[dieSize] or 0, step)
                    anyPicked = true
                    Osi.RemoveStatus(casterGuid, goStatus)
                end
            end
        end
        if not anyPicked then return end
        arcanaArmed[casterGuid] = nil
        cast = newCast(casterGuid, statEntry, steps)
        casts[castKey] = cast
        Ext.Timer.WaitFor(10000, function() casts[castKey] = nil end)
    end
    -- the hit is what lands on the target, the attack only keeps the running total. a type that
    -- didn't land (immune, or a rider that didn't trigger) isn't paid for
    for _, part in ipairs(cast.parts) do
        local damageEntry
        for _, damage in pairs(hit.DamageList) do
            if tostring(damage.DamageType) == part.kind then damageEntry = damage break end
        end
        if damageEntry then
            local bonus = part.shared
            if bonus then
                if not part.paid then
                    part.paid = true
                    cast.blood = cast.blood + part.cost * part.dice
                end
            else
                cast.blood = cast.blood + part.cost * part.perHit
                bonus = rerollDice(cast, part, part.perHit)
            end
            local before = damageEntry.Amount
            damageEntry.Amount = math.max(0, before + bonus)
            local added = damageEntry.Amount - before
            hit.TotalDamageDone = hit.TotalDamageDone + added
            for _, damage in pairs(event.Attack.DamageList) do
                if tostring(damage.DamageType) == part.kind then damage.Amount = damage.Amount + added break end
            end
            event.Attack.TotalDamageDone = event.Attack.TotalDamageDone + added
            log(spellName, part.kind, before, "->", damageEntry.Amount)
        end
    end
end)

-- Psychic Pressure: the spell it was used on is safe from Fractured Focus
local pressured = {}
local pressureCast = {}
local lastCast = {}

local function canPressure(caster, spellName)
    if not hasStatus(caster, "FV_DELIRIUM") or hasStatus(caster, "FV_PRESSURE_SPENT") then return end
    if Osi.HasPassive(caster, "FV_PsychicPressure") ~= 1 or pressureCast[caster] then return end
    local statEntry = Ext.Stats.Get(spellName)
    if not isSpell(statEntry) or not SAVES[statEntry.TooltipAttackSave or ""] then return end
    return statEntry.SpellSchool == "Enchantment" or (statEntry.TooltipDamageList or ""):find("Psychic")
end

local function applyPressure(caster, target, spellName, storyId)
    pressureCast[caster] = { target = target, story = storyId }
    -- a second pressured spell doesn't undo the first, she may still be concentrating on that one
    local safeSpells = pressured[shortGuid(caster)] or {}
    pressured[shortGuid(caster)] = safeSpells
    safeSpells[rootSpell(spellName)] = true
    Osi.ApplyStatus(caster, "FV_PRESSURE_SPENT", 6, 1, caster)
    Osi.ApplyStatus(target, "FV_PSYCHIC_PRESSURE", -1, 1, caster)
    log("pressure", spellName, "on", target)
    Ext.Timer.WaitFor(800, function() selfHurt(caster, 4) end)
    -- in case CastedSpell never comes (cancelled cast)
    Ext.Timer.WaitFor(15000, function()
        if pressureCast[caster] and pressureCast[caster].story == storyId then
            pressureCast[caster] = nil
            Osi.RemoveStatus(target, "FV_PSYCHIC_PRESSURE")
        end
    end)
end

-- the Blood-Fueled Arcana reaction only asks with this marker on. it goes on while she aims,
-- since the reaction is checked as the cast starts, too early for anything done in UsingSpell
local function arcanaMarker(caster, spellName)
    -- markers for each size the spell's dice can go up to, named by the die so the prompt can say
    -- "d6 to d10". a d8 spell gets d8 to d10 and d8 to d12. ice storm has d8s and d6s, so it
    -- gets both sets and she's asked once per size
    local present = {}
    if hasStatus(caster, "FV_DELIRIUM") and Osi.HasPassive(caster, "FV_BloodFueledArcana") == 1 then
        local statEntry = Ext.Stats.Get(spellName)
        local tooltip = isSpell(statEntry) and statEntry.TooltipDamageList or ""
        local dice = spellDice(tooltip, caster)
        if #dice > 0 then
            -- her client rewrites the prompt so it says "8 dice for 40 HP" and what the spell
            -- averages before and after. split over several attack rolls (scorching ray) only pays
            -- for the hits, so it's "up to". magic missile splits too but never misses
            local perHit = hitDice(statEntry, caster)
            local isAttack = (statEntry.TooltipAttackSave or ""):find("Attack") ~= nil
            local parts = {}
            for _, roll in ipairs(dice) do
                present[roll.die] = true
                parts[#parts + 1] = { die = roll.die, dice = roll.n, split = isAttack and roll.n > (perHit[roll.kind] or roll.n) }
            end
            -- lowest and highest roll of everything the tooltip deals, d12s and flat bonuses too
            local lowest, highest = 0, 0
            for damageExpr in tooltip:gmatch("DealDamage%(([^,]*),") do
                local diceCount, dieSize = damageExpr:match("^(%d+)d(%d+)")
                if not diceCount then
                    dieSize = damageExpr:match("D(%d+)Cantrip")
                    diceCount = dieSize and cantripDice(caster)
                end
                if diceCount then
                    lowest = lowest + tonumber(diceCount)
                    highest = highest + tonumber(diceCount) * tonumber(dieSize)
                end
                local flatBonus = 0
                for extra in damageExpr:gmatch("%+%s*(%d+)") do flatBonus = flatBonus + tonumber(extra) end
                if damageExpr:find("SpellcastingAbilityModifier") then flatBonus = flatBonus + intModifier(caster) end
                lowest, highest = lowest + flatBonus, highest + flatBonus
            end
            Ext.Net.PostMessageToClient(caster, "FV_ArcanaDice", Ext.Json.Stringify({ parts = parts, lo = lowest, hi = highest,
                explode = Osi.HasPassive(caster, "FV_Apotheosis") == 1 }))
        end
    end
    for _, dieSize in ipairs({ 4, 6, 8, 10 }) do
        for step = 1, (12 - dieSize) // 2 do
            if present[dieSize] then
                Osi.ApplyStatus(caster, "FV_ARCANA_OK_" .. dieSize .. "_" .. step, -1, 1, caster)
            else
                Osi.RemoveStatus(caster, "FV_ARCANA_OK_" .. dieSize .. "_" .. step)
            end
        end
    end
end

Ext.Osiris.RegisterListener("StartedPreviewingSpell", 4, "after", function(caster, spellName)
    -- or a quick yes on the next spell gets matched to the one before it
    lastCast[shortGuid(caster)] = nil
    arcanaMarker(caster, spellName)
end)

Ext.Osiris.RegisterListener("UsingSpell", 5, "after", function(caster, spellName, _, _, storyId)
    storySpell[storyId] = spellName
    Osi.RemoveStatus(caster, "FV_AGONY_CHANCE")
    Ext.Timer.WaitFor(10000, function() storySpell[storyId] = nil end)

    local casterId = shortGuid(caster)
    agonyBlood[casterId] = nil
    -- whoever attacks again is past the last prompt. UsingSpell can come after the damage, so not this attack's own
    for _, hits in pairs(agonyHits) do
        if hits[casterId] and hits[casterId].story ~= storyId then hits[casterId] = nil end
    end

    local rootName = rootSpell(spellName)
    -- cast again without Pressure, so it's not safe anymore
    local pressing = pressureCast[caster]
    if pressured[casterId] and not (pressing and pressing.story == storyId) then pressured[casterId][rootName] = nil end
    if rootName == "Target_FV_JaggedCrown" then
        Ext.Timer.WaitFor(800, function() selfHurt(caster, 4) end)
    end
end)

-- the yes and the cast's target can come in either order, whichever is second does it. the windows
-- are long because the cast waits while she reads the reaction prompt
local pressureArmed = {}

local function tryPressure(caster)
    local cast = lastCast[shortGuid(caster)]
    if not cast or Ext.Utils.MonotonicTime() - cast.at > 30000 or not canPressure(caster, cast.spell) then return false end
    lastCast[shortGuid(caster)], pressureArmed[shortGuid(caster)] = nil, nil
    applyPressure(caster, cast.target, cast.spell, cast.story)
    return true
end

local function noteCast(caster, target, spellName, storyId)
    lastCast[shortGuid(caster)] = { target = target, spell = spellName, story = storyId, at = Ext.Utils.MonotonicTime() }
    local armed = pressureArmed[shortGuid(caster)]
    if armed and Ext.Utils.MonotonicTime() - armed < 30000 then tryPressure(caster) end
end

Ext.Osiris.RegisterListener("UsingSpellOnTarget", 6, "after", function(caster, target, spellName, _, _, storyId)
    noteCast(caster, target, spellName, storyId)
end)

Ext.Osiris.RegisterListener("UsingSpellAtPosition", 8, "after", function(caster, x, y, z, spellName, _, _, storyId)
    local enemies = enemiesNear(caster, x, y, z, 6)
    if enemies[1] then noteCast(caster, enemies[1].guid, spellName, storyId) end
end)

Ext.Osiris.RegisterListener("CastedSpell", 5, "after", function(caster, _, _, _, storyId)
    local pending = pressureCast[caster]
    if not pending or pending.story ~= storyId then return end
    Ext.Timer.WaitFor(1500, function()
        Osi.RemoveStatus(pending.target, "FV_PSYCHIC_PRESSURE")
        if pressureCast[caster] == pending then pressureCast[caster] = nil end
    end)
end)

Ext.Osiris.RegisterListener("TurnEnded", 1, "after", function(charGuid)
    if not hasStatus(charGuid, "FV_DELIRIUM") then return end
    local concentration = Ext.Entity.Get(charGuid).Concentration
    local spellName = concentration and concentration.SpellId and concentration.SpellId.Prototype
    if not spellName or spellName == "" then return end
    local rootName, statEntry = rootSpell(spellName)
    if MADNESS[rootName] or (pressured[shortGuid(charGuid)] or {})[rootName] or not statEntry then return end
    local level = statEntry.PowerLevel and statEntry.PowerLevel > 0 and statEntry.PowerLevel or statEntry.Level
    if level < 1 then return end
    log("fractured focus", spellName, "DC", 10 + level)
    Osi.ApplyStatus(charGuid, "FV_FRACTURED_FOCUS_" .. math.min(level, 9), 0, 1, charGuid)
end)

-- damage from anything else. one hit can come in as several damage types, so add them up first
local incoming = {}
Ext.Osiris.RegisterListener("AttackedBy", 7, "after", function(defender, owner, attacker, _, amount, _, storyId)
    if amount <= 0 or not hasStatus(defender, "FV_DELIRIUM") then return end
    -- our own self-damage already went through agony in selfHurt
    if owner == defender or attacker == defender then return end
    local NOBODY = "NULL_00000000-0000-0000-0000-000000000000"
    if attacker == NOBODY then attacker = owner end
    local hitKey = defender .. attacker
    local pendingHit = incoming[hitKey]
    if pendingHit then
        pendingHit.total = pendingHit.total + amount
        return
    end
    incoming[hitKey] = { total = amount, from = owner ~= NOBODY and owner or attacker, attacker = attacker, story = storyId }
    Ext.Timer.WaitFor(300, function()
        local queued = incoming[hitKey]
        incoming[hitKey] = nil
        offerAgony(defender, queued.total, queued.from, queued)
    end)
end)

local preyOf = {}

-- no prompt for this one, a downed character can't answer a reaction
local fracturedBy

local function finalFracture(charGuid, downed)
    if Osi.HasPassive(charGuid, "FV_FinalFracture") ~= 1 or hasStatus(charGuid, "FV_FINAL_FRACTURE_USED") then return end
    Osi.ApplyStatus(charGuid, "FV_FINAL_FRACTURE_USED", -1, 1, charGuid)
    -- the death save failure lives on the downed status itself
    Ext.Timer.WaitFor(200, function()
        for _, status in pairs(Ext.Entity.Get(charGuid).ServerCharacter.Character.StatusManager.Statuses) do
            if status.StatusId == downed then status.DamageFailures = status.DamageFailures + 1 end
        end
    end)
    fracturedBy = charGuid
    Osi.ApplyStatus(charGuid, "FV_FRACTURE_PULSE", 0, 1, charGuid)
    local x, y, z = Osi.GetPosition(charGuid)
    for _, enemy in ipairs(enemiesNear(charGuid, x, y, z, 6)) do
        Osi.ApplyStatus(enemy.guid, "FV_FINAL_FRACTURE_ROLL", 0, 1, charGuid)
    end
    log("final fracture")
end

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, status, cause)
    if status == "FV_MADNESS_PREY" and cause then
        preyOf[shortGuid(cause)] = shortGuid(target)
        return
    end
    if status == "FV_AGONY_GO" then
        -- a yes on a hit can come before the damage has landed, an arrow takes a while. an older hit from the
        -- same attack only counts if nothing newer shows up
        local wizard = shortGuid(target)
        local attempts, saidYes, answer = 0, Ext.Utils.MonotonicTime(), nil
        local function sendAgony()
            answer = answer or agonyAnswer[wizard]
            agonyAnswer[wizard] = nil
            local offer = answeredOffer(wizard, answer)
            local old = offer and offer.at < saidYes - 1000 and not (answer and answer.blood)
            local maxAttempts = not offer and 20 or old and 8 or not answer and 2 or 0
            if attempts < maxAttempts then
                attempts = attempts + 1
                Ext.Timer.WaitFor(250, sendAgony)
                return
            end
            if not offer then return end
            if agonyBlood[wizard] == offer then agonyBlood[wizard] = nil end
            for attacker, hit in pairs(agonyHits[wizard] or {}) do
                if hit == offer then agonyHits[wizard][attacker] = nil end
            end
            if Osi.IsDead(offer.target) == 0 then
                agonyFor[shortGuid(offer.target)] = { src = target, taken = offer.taken }
                log("agony", offer.taken, "->", offer.target)
                Osi.ApplyStatus(offer.target, "FV_AGONY_ROLL", 0, 1, target)
            end
        end
        sendAgony()
        return
    end
    -- the terror is easy to miss when they only cower until their own turn, so they bolt right away
    if status == "FV_SHATTERED_TERROR" and fracturedBy then
        local x, _, z = Osi.GetPosition(fracturedBy)
        local tx, ty, tz = Osi.GetPosition(target)
        local dx, dz = tx - x, tz - z
        local length = math.max(math.sqrt(dx * dx + dz * dz), 0.1)
        Osi.CharacterMoveToPosition(target, x + dx / length * 9, ty, z + dz / length * 9, "Sprint", "", 1)
        return
    end
    local dieSize, steps = status:match("^FV_ARCANA_GO_(%d+)_(%d)$")
    if dieSize then
        -- one entry per die size. with more than one set to always, the biggest one wins
        local now, prev = Ext.Utils.MonotonicTime(), arcanaArmed[shortGuid(target)]
        local picked = prev and now - prev.at < 8000 and prev.steps or {}
        dieSize, steps = tonumber(dieSize), tonumber(steps)
        picked[dieSize] = math.max(picked[dieSize] or 0, steps)
        arcanaArmed[shortGuid(target)] = { at = now, steps = picked }
        return
    end
    if status == "FV_PRESSURE_GO" then
        if not tryPressure(target) then pressureArmed[shortGuid(target)] = Ext.Utils.MonotonicTime() end
        return
    end

    if status == "FV_AGONY_HIT" then
        local stored = agonyFor[shortGuid(target)]
        agonyFor[shortGuid(target)] = nil
        if stored then
            local damage = math.max(Ext.Math.Random(1, 12), stored.taken // 2)
            Osi.ApplyDamage(target, damage, "Psychic", stored.src)
        end
        return
    end
    if status == "FV_DELIRIUM" or not hasStatus(target, "FV_DELIRIUM") then return end
    -- SG_Incapacitated misses stun and sleep, the status type doesn't
    local statEntry = Ext.Stats.Get(status)
    if statEntry and (statEntry.StatusType == "INCAPACITATED" or statEntry.StatusType == "DOWNED") then
        if statEntry.StatusType == "DOWNED" then finalFracture(target, status) end
        Osi.RemoveStatus(target, "FV_DELIRIUM")
    end
end)

-- Point the Madness. the madness AI ignores the preferred-target tag, so the crowned creature
-- gets told to attack the marked one at the start of its turn

Ext.Osiris.RegisterListener("TurnStarted", 1, "after", function(charGuid)
    if not hasStatus(charGuid, "FV_JAGGED_CROWN") then return end
    local caster = statusCause(charGuid, "FV_JAGGED_CROWN")
    local preyGuid = caster and preyOf[caster]
    if not preyGuid or preyGuid == shortGuid(charGuid) or not hasStatus(preyGuid, "FV_MADNESS_PREY") or Osi.IsDead(preyGuid) == 1 then return end
    log("crowned", charGuid, "goes after", preyGuid)
    Ext.Timer.WaitFor(500, function()
        Osi.PurgeOsirisQueue(charGuid)
        Osi.UseSpell(charGuid, "Target_MainHandAttack", preyGuid)
    end)
end)

Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function(target, status)
    if status == "FV_DELIRIUM" then pressured[shortGuid(target)] = nil end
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
local function catchUp(charGuid)
    if Osi.HasPassive(charGuid, "FV_UnboundDelirium") == 1 then return end
    local classes = Ext.Entity.Get(charGuid).Classes
    if not classes then return end
    for _, classEntry in ipairs(classes.Classes) do
        if tostring(classEntry.SubClassUUID) == SUBCLASS and classEntry.Level >= FV_SubclassLevel() then
            for _, passive in ipairs(FIRST_PASSIVES) do Osi.AddPassive(charGuid, passive) end
            for _, spellName in ipairs({ "Target_MindSliver", "Target_DissonantWhispers", "Target_CrownOfMadness" }) do
                Osi.AddSpell(charGuid, spellName, 0, 1)
            end
            Osi.AddBoosts(charGuid, "ActionResource(FV_Delirium,2,0)", "", "")
            return
        end
    end
end

local function patchOld()
    for _, row in pairs(Osi.DB_Players:Get(nil)) do
        for visible, hidden in pairs(SPLIT) do
            if Osi.HasPassive(row[1], visible) == 1 and Osi.HasPassive(row[1], hidden) == 0 then
                Osi.AddPassive(row[1], hidden)
            end
        end
        for _, toggle in ipairs(OLD_TOGGLES) do
            if hasStatus(row[1], toggle) then Osi.RemoveStatus(row[1], toggle) end
        end
    end
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function()
    for _, row in pairs(Osi.DB_Players:Get(nil)) do catchUp(row[1]) end
    patchOld()
end)
Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(character)
    catchUp(character)
    patchOld()
end)

-- the level's own passives land a moment after LeveledUp. catching up before that hands out
-- everything twice, Delirium charges too
local levelUps = {}
Ext.Osiris.RegisterListener("LeveledUp", 1, "after", function(character)
    patchOld()
    local count = (levelUps[character] or 0) + 1
    levelUps[character] = count
    Ext.Timer.WaitFor(4000, function()
        if levelUps[character] == count then catchUp(character) end
    end)
end)
