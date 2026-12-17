import sys, uuid, re, os

root = sys.argv[1]
stats_dir = root + "/Public/FracturedVessel_1248e447-3a32-4a17-bc49-9aa40bb3b2a9/Stats/Generated/Data"
MARK = "// stage 2-3\n"
NS = uuid.UUID("1248e447-3a32-4a17-bc49-9aa40bb3b2a9")
text = {}

def loca(key, english):
    hex_id = uuid.uuid5(NS, key).hex
    handle = "h%sg%sg%sg%sg%s" % (hex_id[:8], hex_id[8:12], hex_id[12:16], hex_id[16:20], hex_id[20:])
    text[handle] = english
    return handle + ";1"

def loca_sorted(key, english, die, step):
    hex_id = uuid.uuid5(NS, key).hex
    hex_id = f"a0{die:02x}{step:02x}00" + hex_id[8:]
    handle = "h%sg%sg%sg%sg%s" % (hex_id[:8], hex_id[8:12], hex_id[12:16], hex_id[16:20], hex_id[20:])
    text[handle] = english
    return handle + ";1"

CROWN_ANIM = "554a18f7-952e-494a-b301-7702a85d4bc9,,;,,;0149cfd3-d80f-4ce8-8cf7-234e0864ba46,,;1c58959b-8cb1-491d-89b7-2a7d0a593215,,;22dfbbf4-f417-4c84-b39e-2039315961e6,,;,,;5bfbe9f9-4fc3-4f26-b112-43d404db6a89,,;,,;,,"

spells = f'''new entry "Target_FV_EnemiesAbound"
type "SpellData"
data "SpellType" "Target"
using "Target_CrownOfMadness"
data "Level" "3"
data "SpellRoll" "not SavingThrow(Ability.Intelligence, SourceSpellDC())"
data "SpellSuccess" "ApplyStatus(FV_ENEMIES_ABOUND,100,10)"
data "TargetConditions" "not Self() and not Dead() and Character()"
data "Icon" "Spell_Enchantment_CompelledDuel"
data "DisplayName" "{loca('ea_name', 'Enemies Abound')}"
data "Description" "{loca('ea_desc', 'Reach into a creature&apos;s mind and scramble its sense of friend and foe. On a failed Intelligence save it treats every creature around it as an enemy, including its own allies and you.<br><br>Whenever it takes damage it can repeat the save, ending the effect on a success.')}"
data "TooltipAttackSave" "Intelligence"
data "TooltipStatusApply" "ApplyStatus(FV_ENEMIES_ABOUND,100,10)"
data "TooltipUpcastDescription" ""
data "UseCosts" "ActionPoint:1;SpellSlotsGroup:1:1:3"

new entry "Target_FV_JaggedCrown"
type "SpellData"
data "SpellType" "Target"
using "Target_CrownOfMadness"
data "SpellRoll" "not SavingThrow(Ability.Wisdom, SourceSpellDC(), AdvantageOnCharmed())"
data "SpellSuccess" "ApplyStatus(FV_JAGGED_CROWN,100,10)"
data "TargetConditions" "not Ally() and not Dead() and Character() and AbilityGreaterThan('Intelligence',3)"
data "RequirementConditions" "HasStatus('FV_DELIRIUM')"
data "DisplayName" "{loca('jc_name', 'Jagged Crown of Madness')}"
data "Description" "{loca('jc_desc', 'Crown of madness, overridden by your Delirium. Costs you 4 psychic damage on top of the spell slot. Only castable in Delirium.<br><br>Works on any creature with Intelligence 4 or higher, lasts as long as you keep concentrating, and every creature the crowned target hits takes an extra [1]. Use Point the Madness to choose who it goes after.')}"
data "DescriptionParams" "DealDamage(1d12,Psychic)"
data "TooltipStatusApply" "ApplyStatus(FV_JAGGED_CROWN,100,10)"
data "TooltipUpcastDescription" ""

new entry "Target_FV_PointTheMadness"
type "SpellData"
data "SpellType" "Target"
data "TargetRadius" "18"
data "SpellProperties" "ApplyStatus(FV_MADNESS_PREY,100,2)"
data "TargetConditions" "not Self() and not Dead() and Character()"
data "Icon" "Spell_Enchantment_CommandApproach"
data "DisplayName" "{loca('pm_name', 'Point the Madness')}"
data "Description" "{loca('pm_desc', 'Mark a creature. Anyone under your Jagged Crown of Madness goes after it first until your next turn.')}"
data "TooltipStatusApply" "ApplyStatus(FV_MADNESS_PREY,100,2)"
data "UseCosts" "BonusActionPoint:1"
data "SpellAnimation" "{CROWN_ANIM}"
data "VerbalIntent" "Control"
data "SpellStyleGroup" "Class"
data "HitAnimationType" "None"
data "CastSound" "Spell_Cast_Control_CrownOfMadness_L1to3"
data "PrepareEffect" "2fa6b127-6f8a-4150-8be6-6f62b7a85911"
data "CastEffect" "4ca6a918-a46b-4269-b11b-d98fb6694677"
'''

# Blood-Fueled Arcana: one reaction per step, each step pushes every damage die of the spell up one
# size. the blood cost is per die and grows with each step: 2, then 3, 4, 5
STEP_COST = [2, 5, 9, 14]
NL = chr(10)
STEP_WORD = ["one size", "two sizes", "three sizes", "four sizes"]
STEP_SUM = ["2", "5 (2 + 3)", "9 (2 + 3 + 4)", "14 (2 + 3 + 4 + 5)"]
HIDDEN = 'data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"'
ARCANA_ST = ""
ARCANA_INT = ""
# one reaction per starting die and step, so the prompt can name the dice: "d6 to d10 (5 HP per die)"
STEPS = [(die, step) for die in (4, 6, 8, 10) for step in range(1, (12 - die) // 2 + 1)]
for step in range(1, 5):
    plus = f"+{step} die size" + ("s" if step > 1 else "")
    ARCANA_ST += f'''new entry "FV_ARCANA_GO_{step}"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ba_name', 'Blood-Fueled Arcana')}"
data "StackId" "FV_ARCANA_GO_{step}"
{HIDDEN}

new entry "FV_ARCANA_SURGE_{step}"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca(f'bas_step{step}', f'Blood-Fueled Arcana: {plus}')}"
data "Description" "{loca(f'bas_stepdesc{step}', f'Blood-Fueled Arcana pushed this spell&apos;s damage dice up as much as {STEP_WORD[step-1]}.')}"
data "Icon" "Spell_Enchantment_SynapticStatic"
data "StackId" "FV_ARCANA_SURGE"
data "StatusPropertyFlags" "DisablePortraitIndicator"

'''
for die, step in STEPS:
    to_die = die + 2 * step
    # a yes only clears its own die size, so a spell with d8s and d6s still asks about the d6s
    clear = ";".join(f"RemoveStatus(OBSERVER_OBSERVER,FV_ARCANA_OK_{die}_{other_step})" for other_die, other_step in STEPS if other_die == die)
    ARCANA_ST += f'''new entry "FV_ARCANA_GO_{die}_{step}"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ba_name', 'Blood-Fueled Arcana')}"
data "StackId" "FV_ARCANA_GO_{die}_{step}"
{HIDDEN}

new entry "FV_ARCANA_OK_{die}_{step}"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ba_name', 'Blood-Fueled Arcana')}"
data "StackId" "FV_ARCANA_OK_{die}_{step}"
{HIDDEN}

'''
    ARCANA_INT += f'''
new entry "Interrupt_FV_BloodArcana_{die}_{step}"
type "InterruptData"
data "DisplayName" "{loca_sorted(f'bai_name_{die}_{step}', f'Blood-Fueled Arcana{NL}d{die} to d{to_die}: {STEP_COST[step-1]} HP per die', die, step)}"
data "Description" "{loca(f'bai_desc_{die}_{step}', f'Every d{die} this spell rolls for damage becomes a d{to_die}. Spells with more than one die size ask once for each. A die costs 2 HP for one size up, 5 for two, 9 for three and 14 for four, paid once the spell lands. Temporary hit points go first.')}"
data "Icon" "Spell_Enchantment_SynapticStatic"
data "InterruptContext" "OnSpellCast"
data "InterruptContextScope" "Self"
data "Container" "YesNoDecision"
data "Conditions" "Self(context.Source,context.Observer) and HasStatus('FV_DELIRIUM',context.Observer) and HasStatus('FV_ARCANA_OK_{die}_{step}',context.Observer) and IsSpell() and not AnyEntityIsItem()"
data "Properties" "{clear};ApplyStatus(OBSERVER_OBSERVER,FV_ARCANA_GO_{die}_{step},100,1)"
data "InterruptDefaultValue" "Ask;Enabled"
'''

statuses = f'''new entry "FV_ENEMIES_ABOUND"
type "StatusData"
data "StatusType" "BOOST"
using "CROWN_OF_MADNESS"
data "DisplayName" "{loca('eas_name', 'Enemies Abound')}"
data "Description" "{loca('eas_desc', 'Can&apos;t tell friend from foe and treats every creature as an enemy. Repeats the Intelligence save whenever it takes damage.')}"
data "Icon" "Spell_Enchantment_CompelledDuel"
data "StackId" "FV_ENEMIES_ABOUND"
data "Boosts" "AiArchetypeOverride(madness,99);DetectDisturbancesBlock(true)"
data "RemoveConditions" "SavingThrow(Ability.Intelligence, SourceSpellDC())"
data "RemoveEvents" "OnDamage"
data "TooltipSave" "Intelligence"

new entry "FV_JAGGED_CROWN"
type "StatusData"
data "StatusType" "BOOST"
using "CROWN_OF_MADNESS"
data "DisplayName" "{loca('jcs_name', 'Jagged Crown of Madness')}"
data "Description" "{loca('jcs_desc', 'Attacks whoever the caster points it at. Every creature it hits takes an extra [1]. Makes a Wisdom save at the end of each turn.')}"
data "DescriptionParams" "DealDamage(1d12,Psychic)"
data "Passives" "FV_PsychicLash"

new entry "FV_MADNESS_PREY"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('prey_name', 'Marked by Madness')}"
data "Description" "{loca('prey_desc', 'Anyone under a Jagged Crown of Madness goes after this creature first.')}"
data "Icon" "Spell_Enchantment_CommandApproach"
data "StackId" "FV_MADNESS_PREY"
data "Boosts" "Tag(AI_PREFERRED_TARGET)"
data "StatusPropertyFlags" ""

new entry "FV_PRESSURE_ON"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('pon_name', 'Psychic Pressure')}"
data "StackId" "FV_PRESSURE_ON"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

new entry "FV_PRESSURE_SPENT"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('psp_name', 'Psychic Pressure Used')}"
data "Description" "{loca('psp_desc', 'Psychic Pressure is used up until your next turn.')}"
data "Icon" "Spell_Enchantment_Hex_Intelligence"
data "StackId" "FV_PRESSURE_SPENT"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog"

new entry "FV_PSYCHIC_PRESSURE"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('pp_name', 'Psychic Pressure')}"
data "Description" "{loca('pp_desc', 'Has disadvantage on its saving throw against this spell.')}"
data "Icon" "Spell_Enchantment_Hex_Intelligence"
data "StackId" "FV_PSYCHIC_PRESSURE"
data "Boosts" "Disadvantage(SavingThrow)"

new entry "FV_AGONY_ON"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('aon_name', 'Sympathetic Agony')}"
data "StackId" "FV_AGONY_ON"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

new entry "FV_AGONY_ROLL"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "Description" "{loca('ag_desc', 'Shares the Fractured Mind&apos;s pain.')}"
data "Icon" "Spell_Enchantment_Bane"
data "StackId" "FV_AGONY_ROLL"
data "StatusPropertyFlags" "DisableOverhead;DisablePortraitIndicator"
data "OnApplyRoll" "not SavingThrow(Ability.Intelligence, SourceSpellDC())"
data "OnApplySuccess" "ApplyStatus(FV_AGONY_HIT,100,0)"

new entry "FV_AGONY_HIT"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "StackId" "FV_AGONY_HIT"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

new entry "FV_AGONY_CHANCE"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "StackId" "FV_AGONY_CHANCE"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

new entry "FV_AGONY_GO"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "StackId" "FV_AGONY_GO"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

new entry "FV_PRESSURE_GO"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('pp_name', 'Psychic Pressure')}"
data "StackId" "FV_PRESSURE_GO"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

{ARCANA_ST}new entry "FV_DEEP_RESERVOIR"
type "StatusData"
data "StatusType" "BOOST"
using "FV_VOLATILE_RESERVOIR"
data "DisplayName" "{loca('dr_name', 'Deepened Reservoir')}"
data "Description" "{loca('dr_desc', '[1] from Unbound Delirium (three times your Wizard level plus your Intelligence modifier).')}"
data "DescriptionParams" "GainTemporaryHitPoints(ClassLevel(Wizard)*3+IntelligenceModifier)"
data "Boosts" "TemporaryHP(3*ClassLevel(Wizard)+IntelligenceModifier)"

new entry "FV_FINAL_FRACTURE_USED"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ffu_name', 'Final Fracture Spent')}"
data "Description" "{loca('ffu_desc', 'Final Fracture comes back after a long rest.')}"
data "Icon" "Spell_Enchantment_CommandFlee"
data "StackId" "FV_FINAL_FRACTURE_USED"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog"

new entry "FV_FRACTURE_PULSE"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ff_name', 'Final Fracture')}"
data "StackId" "FV_FRACTURE_PULSE"
data "ApplyEffect" "3af115ba-0e7c-4580-a553-0039a34ff8b1"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"

new entry "FV_FINAL_FRACTURE_ROLL"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ff_name', 'Final Fracture')}"
data "Description" "{loca('ffr_desc', 'Caught in a shattering mind.')}"
data "Icon" "Spell_Enchantment_CommandFlee"
data "StackId" "FV_FINAL_FRACTURE_ROLL"
data "StatusPropertyFlags" "DisableOverhead;DisablePortraitIndicator"
data "OnApplyRoll" "not SavingThrow(Ability.Wisdom, SourceSpellDC())"
data "OnApplySuccess" "ApplyStatus(FV_SHATTERED_TERROR,100,1)"
'''

fear = f'''new entry "FV_SHATTERED_TERROR"
type "StatusData"
data "StatusType" "FEAR"
using "FEARED"
data "DisplayName" "{loca('st_name', 'Shattered Terror')}"
data "Description" "{loca('st_desc', 'Frightened by a Fractured Mind&apos;s collapse. Runs as far away as it can.')}"
data "Icon" "Spell_Enchantment_CommandFlee"
data "StackId" "FV_SHATTERED_TERROR"
data "RemoveConditions" ""
data "RemoveEvents" ""
'''

passives = f'''new entry "FV_SovereignOfDelirium"
type "PassiveData"
data "DisplayName" "{loca('sov_name', 'Sovereign of Delirium')}"
data "Description" "{loca('sov_desc', 'Your madness spills outward. You learn Jagged Crown of Madness, a version of crown of madness you can only cast in Delirium, for 4 psychic damage. It works on any creature with Intelligence 4 or higher, lasts as long as you concentrate, and adds [1] to every hit the crowned creature lands.<br><br>You also learn Point the Madness, a bonus action that picks who the crowned creature goes after.')}"
data "DescriptionParams" "DealDamage(1d12,Psychic)"
data "Icon" "Spell_Enchantment_CrownOfMadness"
data "Properties" "Highlighted"

new entry "FV_PsychicLash"
type "PassiveData"
data "DisplayName" "{loca('lash_name', 'Psychic Lash')}"
data "Description" "{loca('lash_desc', 'Every creature this one hits takes an extra [1].')}"
data "DescriptionParams" "DealDamage(1d12,Psychic)"
data "Icon" "Spell_Enchantment_CrownOfMadness"
data "StatsFunctorContext" "OnAttack"
data "Conditions" "HasDamageEffectFlag(DamageFlags.Hit) and not IsMiss()"
data "StatsFunctors" "DealDamage(1d12,Psychic,Magical)"

new entry "FV_PsychicPressure"
type "PassiveData"
data "DisplayName" "{loca('pp_name', 'Psychic Pressure')}"
data "Description" "{loca('ppp_desc2', 'While in Delirium, once per turn, when you cast an Enchantment spell or a spell that deals psychic damage and calls for a saving throw, you can take 4 psychic damage to give its first target disadvantage on the save. Fractured Focus leaves your concentration on that spell alone.<br><br>You get asked when you cast. Set it to always or never in the Reactions panel.')}"
data "Icon" "Spell_Enchantment_Hex_Intelligence"
data "Properties" "Highlighted"

new entry "FV_SympatheticAgony"
type "PassiveData"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "Description" "{loca('agp_desc2', 'While in Delirium, when you take damage, including from your own features, you can use your reaction to make a creature within [1] share it. The creature that hurt you is picked if it&apos;s in range, otherwise the nearest enemy. It makes an Intelligence save, and on a fail takes [2] or half the damage you took, whichever is higher.<br><br>It asks you like any other reaction. Set it to always or never in the Reactions panel.')}"
data "DescriptionParams" "Distance(9);DealDamage(1d12,Psychic)"
data "Icon" "Spell_Enchantment_Bane"
data "Properties" "Highlighted"

new entry "FV_Apotheosis"
type "PassiveData"
data "DisplayName" "{loca('apo_name', 'Apotheosis of the Shattered Mind')}"
data "Description" "{loca('apo_desc', 'Deepened Reservoir: Delirium gives you [1] instead (three times your Wizard level plus your Intelligence modifier).<br><br>Siphoning Overdrive: a 12 on a die upgraded by Blood-Fueled Arcana explodes into another d12, and you regain hit points equal to your Intelligence modifier for each one.')}"
data "DescriptionParams" "GainTemporaryHitPoints(ClassLevel(Wizard)*3+IntelligenceModifier)"
data "Icon" "Spell_Enchantment_CrownOfMadness"
data "Properties" "Highlighted"

new entry "FV_FinalFracture"
type "PassiveData"
data "DisplayName" "{loca('ff_name', 'Final Fracture')}"
data "Description" "{loca('ffp_desc3', 'When you go down while in Delirium, your mind shatters outward. You take one failed death saving throw, and every enemy within [1] makes a Wisdom save or is frightened and runs from you until the end of its next turn.<br><br>Once per long rest. It happens on its own: a downed character can&apos;t answer a reaction.')}"
data "DescriptionParams" "Distance(6)"
data "Icon" "Spell_Enchantment_CommandFlee"
data "Properties" "Highlighted"

new entry "FV_PsychicPressureBoosts"
type "PassiveData"
data "DisplayName" "{loca('pp_name', 'Psychic Pressure')}"
data "Properties" "IsHidden"
data "Boosts" "UnlockInterrupt(Interrupt_FV_PsychicPressure)"

new entry "FV_SympatheticAgonyBoosts"
type "PassiveData"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "Properties" "IsHidden"
data "Boosts" "UnlockInterrupt(Interrupt_FV_SympatheticAgony);UnlockInterrupt(Interrupt_FV_SympatheticAgonySelf)"
'''

statuses += f'''
new entry "FV_FINAL_FRACTURE_OFF"
type "StatusData"
data "StatusType" "BOOST"
data "DisplayName" "{loca('ff_name', 'Final Fracture')}"
data "StackId" "FV_FINAL_FRACTURE_OFF"
data "StatusPropertyFlags" "DisableOverhead;DisableCombatlog;DisablePortraitIndicator"
'''

def write_stats(name, body, mark):
    path = stats_dir + "/" + name
    old = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
    if mark and MARK in old:
        old = old[:old.index(MARK)]
    with open(path, "w", encoding="utf-8", newline="\n") as out:
        out.write((old.rstrip("\n") + "\n" + MARK + "\n" if mark else "") + body)

write_stats("Spell_Target.txt", spells, False)
write_stats("Status_FEAR.txt", fear, False)
write_stats("Status_BOOST.txt", statuses, True)
write_stats("Passive.txt", passives, True)

interrupts = f'''new entry "Interrupt_FV_SympatheticAgony"
type "InterruptData"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "Description" "{loca('agi_desc', 'You just took damage. Make a creature within [1] share it: it makes an Intelligence save, and on a fail takes [2] or half the damage you took, whichever is higher.')}"
data "DescriptionParams" "Distance(9);DealDamage(1d12,Psychic)"
data "Icon" "Spell_Enchantment_Bane"
data "InterruptContext" "OnCastHit"
data "InterruptContextScope" "Self"
data "Container" "YesNoDecision"
data "Conditions" "IsAbleToReact(context.Observer) and Self(context.Target,context.Observer) and not Self(context.Source,context.Observer) and HasStatus('FV_DELIRIUM',context.Observer) and HasFunctor(StatsFunctorType.DealDamage) and IsHit() and not AnyEntityIsItem()"
data "Properties" "ApplyStatus(OBSERVER_OBSERVER,FV_AGONY_GO,100,1)"
data "Cost" "ReactionActionPoint:1"
data "InterruptDefaultValue" "Ask;Enabled"

new entry "Interrupt_FV_SympatheticAgonySelf"
type "InterruptData"
data "DisplayName" "{loca('ag_name', 'Sympathetic Agony')}"
data "Description" "{loca('agis_desc', 'You just paid blood for your own magic. Make a creature within [1] share it: it makes an Intelligence save, and on a fail takes [2] or half the blood you paid, whichever is higher.')}"
data "DescriptionParams" "Distance(9);DealDamage(1d12,Psychic)"
data "Icon" "Spell_Enchantment_Bane"
data "InterruptContext" "OnStatusApplied"
data "InterruptContextScope" "Self"
data "Container" "YesNoDecision"
data "Conditions" "Self(context.Target,context.Observer) and HasStatus('FV_AGONY_CHANCE',context.Observer) and IsAbleToReact(context.Observer)"
data "Properties" "RemoveStatus(OBSERVER_OBSERVER,FV_AGONY_CHANCE);ApplyStatus(OBSERVER_OBSERVER,FV_AGONY_GO,100,1)"
data "Cost" "ReactionActionPoint:1"
data "InterruptDefaultValue" "Ask;Enabled"

new entry "Interrupt_FV_PsychicPressure"
type "InterruptData"
data "DisplayName" "{loca('pp_name', 'Psychic Pressure')}"
data "Description" "{loca('ppi_desc', 'Take 4 psychic damage to give this spell&apos;s first target disadvantage on its saving throw. Fractured Focus leaves your concentration on it alone.')}"
data "Icon" "Spell_Enchantment_Hex_Intelligence"
data "InterruptContext" "OnSpellCast"
data "InterruptContextScope" "Self"
data "Container" "YesNoDecision"
data "Conditions" "Self(context.Source,context.Observer) and HasStatus('FV_DELIRIUM',context.Observer) and not HasStatus('FV_PRESSURE_SPENT',context.Observer) and IsSpell() and not AnyEntityIsItem() and HasStringInSpellRoll('SavingThrow') and (IsSpellOfSchool(SpellSchool.Enchantment) or SpellDamageTypeIs(DamageType.Psychic))"
data "Properties" "ApplyStatus(OBSERVER_TARGET,FV_PSYCHIC_PRESSURE,100,1);ApplyStatus(OBSERVER_OBSERVER,FV_PRESSURE_GO,100,1)"
data "InterruptDefaultValue" "Ask;Enabled"

{ARCANA_INT}'''
write_stats("Interrupt.txt", interrupts, False)

def escape_xml(english):
    return english.replace("&apos;", "'").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("'", "&apos;")

xml = '<?xml version="1.0" encoding="utf-8"?>\n<contentList>\n'
for handle, english in text.items():
    xml += f'  <content contentuid="{handle}" version="1">{escape_xml(english)}</content>\n'
xml += "</contentList>\n"
open(root + "/Localization/English/FracturedVessel_2.xml", "w", encoding="utf-8", newline="\n").write(xml)
print(len(text), "strings")
