local STEP_COST = { 2, 5, 9, 14 }

-- the server says what dice the spell she's aiming has, so the reaction prompt can show the real
-- total instead of a per-die price. split spells (scorching ray) only pay for the hits that land.
-- a spell with two die sizes gets one prompt per size, each with its own price
Ext.RegisterNetListener("FV_ArcanaDice", function(_, payload)
    local p = Ext.Json.Parse(payload)
    local groups = {}
    for _, part in ipairs(p.parts) do
        local g = groups[part.die] or { dice = 0 }
        g.dice = g.dice + part.dice
        g.split = g.split or part.split
        groups[part.die] = g
    end
    for die, g in pairs(groups) do
        local count = g.dice == 1 and "1 die" or g.dice .. " dice"
        for k = 1, (12 - die) // 2 do
            local stat = Ext.Stats.Get("Interrupt_FV_BloodArcana_" .. die .. "_" .. k)
            if stat then
                local upTo = g.split and "up to " or ""
                -- each size up adds 2 to a die's top roll, the bottom stays 1
                -- a 12 explodes at level 14, so a d12 has no real top
                local open = p.explode and die + 2 * k == 12 and "+" or ""
                local after = string.format("%d-%d%s dmg (was %d-%d)%s", p.lo, p.hi + g.dice * 2 * k, open, p.lo,
                    p.hi, g.split and " if all hit" or "")
                -- short lines, so neither the prompt nor its tooltip wraps them mid-phrase. the
                -- tooltip description is cached after the first hover, so only the name carries numbers
                Ext.Loca.UpdateTranslatedString(stat.DisplayName,
                    string.format("Blood-Fueled Arcana\nd%d to d%d: %s, %s%d HP\n%s", die, die + 2 * k, count,
                        upTo, g.dice * STEP_COST[k], after))
            end
        end
    end
end)
