local STEP_COST = { 2, 5, 9, 14 }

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
        local diceText = group.dice == 1 and "1 die" or group.dice .. " dice"
        for step = 1, (12 - dieSize) // 2 do
            local statEntry = Ext.Stats.Get("Interrupt_FV_BloodArcana_" .. dieSize .. "_" .. step)
            if statEntry then
                local upTo = group.split and "up to " or ""
                -- each size up adds 2 to a die's top roll, the bottom stays 1
                -- a 12 explodes at level 14, so a d12 has no real top
                local openEnd = diceInfo.explode and dieSize + 2 * step == 12 and "+" or ""
                local after = string.format("%d-%d%s dmg (was %d-%d)%s", diceInfo.lo, diceInfo.hi + group.dice * 2 * step, openEnd, diceInfo.lo,
                    diceInfo.hi, group.split and " if all hit" or "")
                -- short lines, so neither the prompt nor its tooltip wraps them mid-phrase. the
                -- tooltip description is cached after the first hover, so only the name carries numbers
                Ext.Loca.UpdateTranslatedString(statEntry.DisplayName,
                    string.format("Blood-Fueled Arcana\nd%d to d%d: %s, %s%d HP\n%s", dieSize, dieSize + 2 * step, diceText,
                        upTo, group.dice * STEP_COST[step], after))
            end
        end
    end
end)
