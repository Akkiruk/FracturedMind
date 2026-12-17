import sys
root = sys.argv[1]
T = "a61f0223-39c6-4b44-86f9-760748d98f2b"
rows = [  # level, row uuid, spell list uuid, spells, delirium uses added, passives
 (3, "16ce5568-4816-4638-a603-02d4cfd70254", "42d11ca8-2018-468d-b120-4b7e0cf782d0", "Target_MindSliver;Target_DissonantWhispers;Target_CrownOfMadness", 2, "FV_UnboundDelirium;FV_UnboundDeliriumBoosts;FV_BloodFueledArcana;FV_BloodFueledArcanaBoosts;FV_ScarredPsyche;FV_ScarredPsycheBoosts"),
 (5, "7ea2d169-8c04-4991-ac14-561cb638b84a", "325e9f8c-4fd7-4eff-9f45-c4bd0758ff15", "Target_FV_EnemiesAbound", 1, ""),
 (6, "39447967-59a0-4fca-9c76-43db1971f86a", "5e0d565e-065a-4cad-abaa-28a3732c12f8", "Target_FV_JaggedCrown;Target_FV_PointTheMadness", 0, "FV_SovereignOfDelirium;FV_PsychicPressure;FV_PsychicPressureBoosts"),
 (7, "4c90e539-96ec-44fa-b05a-e0f64218832f", "8ed60356-1ba2-440d-a958-23b2bb5c2384", "Target_Confusion", 0, ""),
 (9, "9f388224-54b8-4aa2-81a9-2760f8227f88", "98dc0254-477d-4036-986a-ff6a8d751cb5", "Target_SynapticStatic", 1, ""),
 (10, "67c77a61-ad3f-413d-85e4-910b8eedcb27", None, "", 0, "FV_SympatheticAgony;FV_SympatheticAgonyBoosts"),
 (11, "d0bff494-7ff3-4c0c-b88f-9bf8de19762b", "30d2dc4d-b9ff-4bc9-b1c9-8bd6438fa84d", "Target_IrresistibleDance", 0, ""),
 (13, "adc68efb-382d-4869-99da-521fbedb4292", "8dcb43ab-dc5e-4183-88a7-cc774f48ccf2", "Target_Apo_PowerWordPain", 1, ""),
 (14, "6a3237ad-d3ad-4d85-89f1-59a2ad2fd31f", None, "", 0, "FV_Apotheosis;FV_FinalFracture;FV_FinalFractureBoosts"),
 (15, "6fcf8829-58a1-4be2-b153-367e4ed509eb", "fac85024-a9b3-48d7-9335-d118d58f21fd", "Target_Feeblemind", 0, ""),
 (17, "cf2d1dba-c3a0-42be-a2f1-390bb0eed750", "c93a8f5a-5660-4da4-a0e5-04134629cd6e", "Target_Apo_Weird", 1, ""),
]
head = '<?xml version="1.0" encoding="UTF-8"?>\n<save>\n    <version major="4" minor="8" revision="0" build="500"/>\n    <region id="%s">\n        <node id="root">\n            <children>\n'
tail = '            </children>\n        </node>\n    </region>\n</save>\n'
a = lambda k, t, v: f'                    <attribute id="{k}" type="{t}" value="{v}"/>\n'
p = head % "Progressions"
for lvl, uid, sl, spells, uses, pas in rows:
    p += '                <node id="Progression">\n'
    if uses: p += a("Boosts", "LSString", f"ActionResource(FV_Delirium,{uses},0)")
    p += a("Level", "uint8", lvl) + a("Name", "LSString", "FracturedVessel")
    if pas: p += a("PassivesAdded", "LSString", pas)
    p += a("ProgressionType", "uint8", 1)
    if sl: p += a("Selectors", "LSString", f"AddSpells({sl},,,,AlwaysPrepared)")
    p += a("TableUUID", "guid", T) + a("UUID", "guid", uid)
    p += '                </node>\n'
open(root + "/Progressions/Progressions.lsx", "w", newline="\n").write(p + tail)
s = head % "SpellLists"
for lvl, uid, sl, spells, uses, pas in rows:
    if not sl: continue
    s += '                <node id="SpellList">\n' + a("Comment", "LSString", f"Fractured Vessel {lvl}") + a("Spells", "LSString", spells) + a("UUID", "guid", sl) + '                </node>\n'
open(root + "/Lists/SpellLists.lsx", "w", newline="\n").write(s + tail)
