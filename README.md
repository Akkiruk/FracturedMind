# School of the Fractured Mind

Source for School of the Fractured Mind, a wizard subclass for Baldur's Gate 3: https://www.nexusmods.com/baldursgate3/mods/27366

My girlfriend made this subclass for her own D&D campaign and I turned it into a mod so she could play it in our game. You go mad on purpose, pay for bigger spells in blood, and don't always get to pick who gets hurt. Needs Script Extender.

`mod` is the mod as it goes in the pak. `tools/fv_gen.py` and `tools/fv_stage23.py` write the progressions, spell lists and the stage 2 and 3 stats into it, so change those scripts instead of the generated files and rerun them. The `make_icon*.py` scripts made the icons in `tools/icon-final`.

Packed with LSLib's Divine like any other mod folder. Run `luac -p` over the Lua first (swap `//` for `/`, luac is 5.1), one syntax error stops all of the mod's Lua without any message.

MIT licensed, see LICENSE. Subclass design by my girlfriend.
