-- The subclass was built on DnD 5.5e AIO, which supplies Mind Sliver, Synaptic Static, their icons,
-- and moves the wizard's subclass pick to level 3, and on Path to Apotheosis for the 13+ spells.
-- Whatever of that is missing gets filled in here, same numbers as the originals.
local AIO = "897914ef-5c96-053c-44af-0be823f895fe"
local FIRST_LEVEL = "16ce5568-4816-4638-a603-02d4cfd70254"
local WIZARD = "a865965f-501b-46e9-9eaa-7748e8c04d09"

-- AIO icons we use, and base game ones that read close enough
local ICONS = {
    Spell_Enchantment_MindSliver = "Spell_Illusion_PhantasmalKiller",
    Spell_Enchantment_SynapticStatic = "Spell_Necromancy_VampiricTouch",
}

local function addMindSliver()
    local status = Ext.Stats.Create("FV_MIND_SLIVER", "StatusData")
    status.StatusType = "BOOST"
    status.DisplayName = "h31f4be5fg1b07g4954g833bg7d672355ff3d;1"
    status.Description = "hccefa034g6cdag4251g96f7g492554a83e87;1"
    status.Icon = ICONS.Spell_Enchantment_MindSliver
    status.StackId = "FV_MIND_SLIVER"
    status.Boosts = "RollBonus(SavingThrow,-1d4)"
    status:Sync()

    local spell = Ext.Stats.Create("Target_MindSliver", "SpellData", "Target_ViciousMockery")
    spell.DisplayName = "h31f4be5fg1b07g4954g833bg7d672355ff3d;1"
    spell.Description = "h964d0a05g4921g4734g918cgabe6ad8d43b2;1"
    spell.DescriptionParams = "DealDamage(LevelMapValue(D6Cantrip),Psychic)"
    spell.Icon = ICONS.Spell_Enchantment_MindSliver
    spell.SpellSchool = "Enchantment"
    spell.TargetRadius = "18"
    spell.SpellRoll = "not SavingThrow(Ability.Intelligence, SourceSpellDC())"
    spell:SetRawAttribute("SpellSuccess", "DealDamage(LevelMapValue(D6Cantrip),Psychic);ApplyStatus(FV_MIND_SLIVER,100,2)")
    spell.TooltipDamageList = "DealDamage(LevelMapValue(D6Cantrip),Psychic)"
    spell.TooltipAttackSave = "Intelligence"
    spell.TooltipStatusApply = "ApplyStatus(FV_MIND_SLIVER,100,2)"
    spell.SpellFlags = {"HasVerbalComponent", "IsSpell", "IsHarmful"}
    spell:Sync()
end

local function addSynapticStatic()
    local status = Ext.Stats.Create("FV_SYNAPTIC_STATIC", "StatusData", "BANE")
    status.DisplayName = "h9d008537g574dg4adbga645gfc365305a84e;1"
    status.Description = "hf7cc7254g3b92g447fgad13gdc748d7b4101;1"
    status.Icon = ICONS.Spell_Enchantment_SynapticStatic
    status.StackId = "FV_SYNAPTIC_STATIC"
    status.Boosts = "RollBonus(Attack,-1d6);RollBonus(SavingThrow,-1d6);RollBonus(DeathSavingThrow,-1d6)"
    status.TickType = "EndTurn"
    status.TooltipSave = "Intelligence"
    status:SetRawAttribute("OnTickRoll", "SavingThrow(Ability.Intelligence, SourceSpellDC())")
    status:SetRawAttribute("OnTickSuccess", "RemoveStatus(FV_SYNAPTIC_STATIC)")
    status:Sync()

    -- 8d6 at 5th level, one more d6 per slot above
    for level = 5, 9 do
        local dice = (level + 3) .. "d6"
        local spellName = level == 5 and "Target_SynapticStatic" or ("Target_SynapticStatic_" .. level)
        local spell = Ext.Stats.Create(spellName, "SpellData", level == 5 and "Target_Shatter" or "Target_SynapticStatic")
        spell.Level = 5
        spell.DisplayName = "hea55b150gf4f4g4701gb938g05b069757b73;1"
        spell.Description = "hf28c39d7g20d7g4004gbe55gf7347915cab9;1"
        spell.DescriptionParams = "Distance(6);DealDamage(" .. dice .. ",Psychic)"
        spell.Icon = ICONS.Spell_Enchantment_SynapticStatic
        spell.SpellSchool = "Enchantment"
        spell.TargetRadius = "36"
        spell.AreaRadius = 6
        spell.DamageType = "Psychic"
        spell.DeathType = "Psychic"
        spell.SpellRoll = "not SavingThrow(Ability.Intelligence, SourceSpellDC())"
        spell:SetRawAttribute("SpellSuccess", "DealDamage(" .. dice .. ",Psychic);ApplyStatus(FV_SYNAPTIC_STATIC,100,10)")
        spell:SetRawAttribute("SpellFail", "DealDamage(" .. dice .. "/2,Psychic)")
        spell.TooltipDamageList = "DealDamage(" .. dice .. ",Psychic)"
        spell.TooltipAttackSave = "Intelligence"
        spell.TooltipStatusApply = "ApplyStatus(FV_SYNAPTIC_STATIC,100,10)"
        spell.TooltipUpcastDescriptionParams = "DealDamage(1d6,Psychic)"
        spell.UseCosts = "ActionPoint:1;SpellSlotsGroup:1:1:" .. level
        if level > 5 then
            spell.RootSpellID = "Target_SynapticStatic"
            spell.PowerLevel = level
        end
        spell:Sync()
    end
end

-- the level 13, 15 and 17 spells from Path to Apotheosis, for games that go past 12 some other way
local function addPowerWordPain()
    local status = Ext.Stats.Create("FV_POWER_WORD_PAIN", "StatusData")
    status.StatusType = "BOOST"
    status.DisplayName = "h1f32f5bbg305ag4d54gb5afgc17904663892;1"
    status.Description = "h30200114ge3b2g4ebfgb0a2g5b83b3b803ce;1"
    status.Icon = "Spell_Enchantment_PowerWordKill"
    status.StackId = "FV_POWER_WORD_PAIN"
    status.Boosts = "ActionResourceOverride(Movement,3,0);Disadvantage(AttackRoll);Disadvantage(AllAbilities);"
        .. "Disadvantage(SavingThrow,Strength);Disadvantage(SavingThrow,Dexterity);Disadvantage(SavingThrow,Intelligence);"
        .. "Disadvantage(SavingThrow,Wisdom);Disadvantage(SavingThrow,Charisma)"
    status.TickType = "EndTurn"
    status.RemoveConditions = "SavingThrow(Ability.Constitution, SourceSpellDC())"
    status.RemoveEvents = {"OnTurn"}
    status:Sync()

    local spell = Ext.Stats.Create("Target_Apo_PowerWordPain", "SpellData", "Target_PowerWordKill")
    spell.Level = 7
    spell.DisplayName = "h1f32f5bbg305ag4d54gb5afgc17904663892;1"
    spell.Description = "hbd711cfbgf1c3g4ebcg8f2fg9b3039fd9499;1"
    spell.DescriptionParams = "DealDamage(6d8,Force)"
    spell.SpellSchool = "Enchantment"
    spell.TargetRadius = "18"
    spell.UseCosts = "ActionPoint:1;SpellSlotsGroup:1:1:7"
    spell:SetRawAttribute("SpellProperties", "DealDamage(6d8,Force,Magical);IF(HasHPLessThan(101)):ApplyStatus(FV_POWER_WORD_PAIN,100,10)")
    spell.TooltipDamageList = "DealDamage(6d8,Force)"
    spell.TooltipStatusApply = "ApplyStatus(FV_POWER_WORD_PAIN,100,10)"
    spell:Sync()
end

local function addFeeblemind()
    local status = Ext.Stats.Create("FV_FEEBLEMIND", "StatusData")
    status.StatusType = "BOOST"
    status.DisplayName = "hd48c437bg7a37g47cfgb982g1ff6ea3ce952;1"
    status.Description = "h0062ea4agfe7ag4a32g92cdgeb7a52abfb1f;1"
    status.Icon = "Spell_Enchantment_DominatePerson"
    status.StackId = "FV_FEEBLEMIND"
    status.Boosts = "BlockSpellCast();Ability(Intelligence,-20);Ability(Charisma,-20)"
    status.TickType = "EndTurn"
    status.TooltipSave = "Intelligence"
    status:SetRawAttribute("OnTickRoll", "SavingThrow(Ability.Intelligence, SourceSpellDC())")
    status:SetRawAttribute("OnTickSuccess", "RemoveStatus(FV_FEEBLEMIND)")
    status:Sync()

    local spell = Ext.Stats.Create("Target_Feeblemind", "SpellData", "Target_MindSliver")
    spell.Level = 8
    spell.DisplayName = "hd48c437bg7a37g47cfgb982g1ff6ea3ce952;1"
    spell.Description = "hab1042ebg7f3ag4265g9708g8d8e5ab63148;1"
    spell.DescriptionParams = "DealDamage(4d6,Psychic)"
    spell.Icon = "Spell_Enchantment_DominatePerson"
    spell.TargetRadius = "18"
    spell.UseCosts = "ActionPoint:1;SpellSlotsGroup:1:1:8"
    spell.SpellRoll = "not SavingThrow(Ability.Intelligence, SourceSpellDC())"
    spell:SetRawAttribute("SpellSuccess", "DealDamage(4d6,Psychic);ApplyStatus(FV_FEEBLEMIND,100,10)")
    spell:SetRawAttribute("SpellFail", "DealDamage(4d6,Psychic)")
    spell.TooltipDamageList = "DealDamage(4d6,Psychic)"
    spell.TooltipStatusApply = "ApplyStatus(FV_FEEBLEMIND,100,10)"
    spell.SpellFlags = {"HasVerbalComponent", "HasSomaticComponent", "IsSpell", "IsHarmful"}
    spell:Sync()
end

local function addWeird()
    local spell = Ext.Stats.Create("Target_Apo_Weird", "SpellData", "Target_SynapticStatic")
    spell.Level = 9
    spell.DisplayName = "h57620c00g9d7dg474bg985fg76a1863ff86f;1"
    spell.Description = "hb21bdd20gc385g417dg9b53g015049fe9781;1"
    spell.DescriptionParams = "Distance(9);DealDamage(12d10,Psychic)"
    spell.Icon = "Spell_Illusion_PhantasmalForce"
    spell.SpellSchool = "Illusion"
    spell.AreaRadius = 9
    spell.UseCosts = "ActionPoint:1;SpellSlotsGroup:1:1:9"
    spell.RootSpellID = ""
    spell.PowerLevel = 0
    spell.SpellRoll = "not SavingThrow(Ability.Wisdom, SourceSpellDC())"
    spell:SetRawAttribute("SpellSuccess", "DealDamage(12d10,Psychic,Magical);ApplyStatus(FRIGHTENED,100,2)")
    spell:SetRawAttribute("SpellFail", "DealDamage((12d10)/2,Psychic,Magical)")
    spell.TooltipDamageList = "DealDamage(12d10,Psychic)"
    spell.TooltipAttackSave = "Wisdom"
    spell.TooltipStatusApply = "ApplyStatus(FRIGHTENED,100,2)"
    spell:Sync()
end

Ext.Events.StatsLoaded:Subscribe(function()
    if not Ext.Stats.Get("Target_MindSliver", nil, false) then addMindSliver() end
    if not Ext.Stats.Get("Target_SynapticStatic", nil, false) then addSynapticStatic() end
    if not Ext.Stats.Get("Target_Apo_PowerWordPain", nil, false) then addPowerWordPain() end
    if not Ext.Stats.Get("Target_Feeblemind", nil, false) then addFeeblemind() end
    if not Ext.Stats.Get("Target_Apo_Weird", nil, false) then addWeird() end
    if Ext.Mod.IsModLoaded(AIO) then return end
    for _, statType in ipairs({"SpellData", "PassiveData", "StatusData", "InterruptData"}) do
        for _, statName in ipairs(Ext.Stats.GetStats(statType)) do
            if statName:find("FV_") then
                local statEntry = Ext.Stats.Get(statName)
                if ICONS[statEntry.Icon] then
                    statEntry.Icon = ICONS[statEntry.Icon]
                    statEntry:Sync()
                end
            end
        end
    end
end)

-- the subclass gets its first features wherever the wizard picks one: 3 with AIO, 2 without
function FV_SubclassLevel()
    local wizTable = tostring(Ext.StaticData.Get(WIZARD, "ClassDescription").ProgressionTableUUID)
    local pickLevel
    for _, progressionId in ipairs(Ext.StaticData.GetAll("Progression")) do
        local progression = Ext.StaticData.Get(progressionId, "Progression")
        if tostring(progression.TableUUID) == wizTable and #progression.SubClasses > 0 and (not pickLevel or progression.Level < pickLevel) then
            pickLevel = progression.Level
        end
    end
    return pickLevel or 3
end

-- static data can get rebuilt after SessionLoaded, so set it again once the game is running
local function moveFirstLevel()
    Ext.StaticData.Get(FIRST_LEVEL, "Progression").Level = FV_SubclassLevel()
end
Ext.Events.SessionLoaded:Subscribe(moveFirstLevel)
Ext.Events.GameStateChanged:Subscribe(function(event)
    if tostring(event.ToState) == "Running" or tostring(event.ToState) == "Menu" then moveFirstLevel() end
end)
