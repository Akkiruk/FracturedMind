local STEP_COST = { 2, 5, 9, 14 }
local SAYS = {      -- FracturedVessel_3.xml
    one = "h9726844dgbe0eg5a78gbe0cg80012396b3fb", more = "h4fd24cc4g4606g50f1g8a34g3b8c20278531",
    upto = "hd0ded2e6g5227g5dbdg816cg700e8587190d", cost = "h4e0bb433gb0e1g5520g9799g26037815075a",
    after = "hf444824dg80b7g5e45g9fa3g5ed254b465e6", all = "hd2435635ga306g58f1g9e4ag9dd2fad6f89d",
    prompt = "h94492d6dg5f10g5fa8gbceag67628b806f69",
}

local function say(key, ...)
    local words = Ext.Loca.GetTranslatedString(SAYS[key]):gsub("<br>", "\n")
    return string.format(words, ...)
end

-- the server says what dice the spell she's aiming has, so the reaction prompt can show the real
-- total instead of a per-die price. split spells (scorching ray) only pay for the hits that land.
-- a spell with two die sizes gets one prompt per size, each with its own price
Ext.RegisterNetListener("FV_ArcanaDice", function(_, payload)
    local diceInfo = Ext.Json.Parse(payload)
    local groups = {}
    for _, part in ipairs(diceInfo.parts) do
        local group = groups[part.die] or { dice = 0 }
        group.dice = group.dice + part.dice
        group.split = group.split or part.split
        groups[part.die] = group
    end
    for dieSize, group in pairs(groups) do
        local diceText = group.dice == 1 and say("one") or say("more", group.dice)
        for step = 1, (12 - dieSize) // 2 do
            local statEntry = Ext.Stats.Get("Interrupt_FV_BloodArcana_" .. dieSize .. "_" .. step)
            if statEntry then
                local cost = say(group.split and "upto" or "cost", group.dice * STEP_COST[step])
                -- each size up adds 2 to a die's top roll, the bottom stays 1
                -- a 12 explodes at level 14, so a d12 has no real top
                local openEnd = diceInfo.explode and dieSize + 2 * step == 12 and "+" or ""
                local after = say("after", diceInfo.lo, diceInfo.hi + group.dice * 2 * step, openEnd, diceInfo.lo, diceInfo.hi)
                if group.split then after = say("all", after) end
                -- short lines, so neither the prompt nor its tooltip wraps them mid-phrase. the
                -- tooltip description is cached after the first hover, so only the name carries numbers
                Ext.Loca.UpdateTranslatedString(statEntry.DisplayName,
                    say("prompt", dieSize, dieSize + 2 * step, diceText, cost, after))
            end
        end
    end
end)
