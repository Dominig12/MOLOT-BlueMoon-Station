# Указатель прямых упоминаний

[Игровой замысел](README.md) · [Интерпретация результатов](audit.md) · [Контракты](architecture.md) · [Приёмка](verification.md)

Снимок `bcd0f5b308`. Из 8459 отслеживаемых DM-файлов совпадения есть в 345. Из них 309 названы непосредственно в [DME](../../tgstation.dme), ещё 36 — в [реестре тестов](../../code/modules/unit_tests/_unit_tests.dm). Это текстовая сверка имён, включая условные включения. Она не доказывает, что ветка исполняется или что тест прошёл.

Это очередь для ревью при миграции. Например, изменение материала руки требует проверить группу «Деталь», изменение способа запуска — также «Вид» и «Узел». Файл может попасть в несколько групп. Ссылки открывают первое совпадение в файле. Число рядом с группой показывает количество разных строк в ней. Объявления, строки, комментарии и сравнения не различались. Косвенные читатели общих полей, TGUI, карты и настройки требуют отдельной трассировки.

| Группа | Какие вопросы искать | Файлов | Строк |
| --- | --- | ---: | ---: |
| Тело | Общий трейт и макрос isrobotic | 159 | 303 |
| Вид | Пути видов, идентификаторы, помощники IPC и ящера | 88 | 310 |
| Деталь | Материал, гибридность, флаги органа, проверка конечности | 107 | 267 |
| Биотип | Маска MOB_ROBOTIC | 39 | 46 |
| Узел | Батарея, связь, конструктор, органы IPC, системный урон, химия, тепло и особенности | 89 | 458 |
| Объединение | Без повторов по паре «файл и строка» | 345 | 1367 |

<details>
<summary>Воспроизведение выборки на Python из корня того же снимка</summary>

```python
from pathlib import Path
import subprocess,re,collections
patterns={
'body':r'\b(?:isrobotic\s*\(|TRAIT_ROBOTIC_ORGANISM\b)',
'species':r'(?:\b(?:isipcperson|issynthliz)\s*\(|/datum/species/(?:ipc|synthliz|mammal/synthetic|android|spectrebot|synth|protean)\b|\bSPECIES_(?:IPC|SYNTH_LIZARD|MAMMAL_SYNTHETIC|SYNTH(_MIL)?|ANDROID|SPECBOT|PROTEAN|HK(?:47|50|51)?)\b)',
'parts':r'\b(?:ROBOTIC_LIMBS|BODYPART_(?:HYBRID|ROBOTIC)|is_robotic_limb|IS_ROBOTIC_ORGAN|ORGAN_(?:SYNTHETIC(?:_EMP)?|ROBOTIC))\b',
'biotype':r'\bMOB_ROBOTIC\b',
'modules':r'\b(?:synth_battery|synth_radio|synth_head_panel_open|battery_panel_open|synth_system|synthetic_radio|synth_constructor|SYNTH_GQ_PER_NUTRITION|TOX_SYSCORRUPT|REAGENT_ROBOTIC_PROCESS|SYNTH_[A-Z_]*COOL[A-Z_]*|TRAIT_BLUEMOON_(?:POWERSAVING|POWERSHARING|COMPLEX_MAINTENANCE|WATER_VULNERABILITY|EMP_VULNERABILITY))\b|/organ/(?:\w+/)+ipc\b'
}
paths=subprocess.check_output(['git','ls-files','-z','--','*.dm']).decode('utf8').strip('\0').split('\0')
hits=collections.defaultdict(dict)
direct=set(s.replace('\\','/') for s in re.findall(r'#include\s+"([^"]+\.dm)"',Path('tgstation.dme').read_text(encoding='utf-8-sig')))
tests=set('code/modules/unit_tests/'+s for s in re.findall(r'#include\s+"([^"]+\.dm)"',Path('code/modules/unit_tests/_unit_tests.dm').read_text(encoding='utf-8-sig')))

joined=re.compile('|'.join(f'(?P<{k}>{v})' for k,v in patterns.items()))
for p in paths:
    data=Path(p).read_text(encoding='utf-8-sig',errors='replace')
    if not joined.search(data): continue
    for i,line in enumerate(data.splitlines(),1):
        for m in joined.finditer(line):hits[p].setdefault(m.lastgroup,set()).add(i)
for path, groups in hits.items():
    print(path, {key: sorted(lines) for key, lines in groups.items()})
print(len(paths), len(hits), len(set(hits) & direct), len(set(hits) & tests))
print(sum(len(set.union(*groups.values())) for groups in hits.values()))
```

</details>

<details>
<summary>code/__BLUEMOONCODE · 4</summary>

- [`_DEFINES/ai_morale.dm`](../../code/__BLUEMOONCODE/_DEFINES/ai_morale.dm#L20) — Биотип 1
- [`_DEFINES/hk_droids.dm`](../../code/__BLUEMOONCODE/_DEFINES/hk_droids.dm#L1) — Вид 4
- [`_DEFINES/mail.dm`](../../code/__BLUEMOONCODE/_DEFINES/mail.dm#L45) — Вид 3
- [`_DEFINES/traits.dm`](../../code/__BLUEMOONCODE/_DEFINES/traits.dm#L8) — Узел 5

</details>

<details>
<summary>code/__DEFINES · 10</summary>

- [`DNA.dm`](../../code/__DEFINES/DNA.dm#L172) — Деталь 1, Узел 1
- [`_flags/item_flags.dm`](../../code/__DEFINES/_flags/item_flags.dm#L50) — Деталь 2
- [`atmospherics.dm`](../../code/__DEFINES/atmospherics.dm#L192) — Узел 9
- [`combat.dm`](../../code/__DEFINES/combat.dm#L17) — Узел 1
- [`is_helpers.dm`](../../code/__DEFINES/is_helpers.dm#L96) — Тело 1, Вид 3
- [`mobs.dm`](../../code/__DEFINES/mobs.dm#L48) — Деталь 5, Биотип 1, Узел 1
- [`protean.dm`](../../code/__DEFINES/protean.dm#L1) — Вид 2
- [`reagents.dm`](../../code/__DEFINES/reagents.dm#L82) — Узел 2
- [`species.dm`](../../code/__DEFINES/species.dm#L5) — Вид 6
- [`traits.dm`](../../code/__DEFINES/traits.dm#L156) — Тело 1

</details>

<details>
<summary>code/__HELPERS · 1</summary>

- [`reagents.dm`](../../code/__HELPERS/reagents.dm#L112) — Тело 1, Узел 2

</details>

<details>
<summary>code/__SPLURTCODE · 1</summary>

- [`DEFINES/species.dm`](../../code/__SPLURTCODE/DEFINES/species.dm#L1) — Вид 1

</details>

<details>
<summary>code/_globalvars · 3</summary>

- [`bitfields.dm`](../../code/_globalvars/bitfields.dm#L104) — Деталь 2, Биотип 1, Узел 1
- [`lists/flavor_misc.dm`](../../code/_globalvars/lists/flavor_misc.dm#L372) — Узел 2
- [`traits.dm`](../../code/_globalvars/traits.dm#L60) — Тело 1

</details>

<details>
<summary>code/_onclick · 3</summary>

- [`hud/hud.dm`](../../code/_onclick/hud/hud.dm#L109) — Тело 1
- [`hud/human.dm`](../../code/_onclick/hud/human.dm#L101) — Тело 1
- [`hud/screen_objects.dm`](../../code/_onclick/hud/screen_objects.dm#L911) — Узел 2

</details>

<details>
<summary>code/_rendering · 1</summary>

- [`fullscreen/fullscreen.dm`](../../code/_rendering/fullscreen/fullscreen.dm#L227) — Тело 3

</details>

<details>
<summary>code/controllers · 1</summary>

- [`subsystem/traumas.dm`](../../code/controllers/subsystem/traumas.dm#L198) — Вид 2

</details>

<details>
<summary>code/datums · 23</summary>

- [`brain_damage/mild.dm`](../../code/datums/brain_damage/mild.dm#L57) — Тело 1
- [`components/caltrop.dm`](../../code/datums/components/caltrop.dm#L37) — Деталь 1
- [`components/embedded.dm`](../../code/datums/components/embedded.dm#L249) — Тело 2
- [`components/mood.dm`](../../code/datums/components/mood.dm#L70) — Тело 2, Узел 2
- [`components/spooky.dm`](../../code/datums/components/spooky.dm#L28) — Вид 2
- [`components/tackle.dm`](../../code/datums/components/tackle.dm#L399) — Тело 1
- [`diseases/advance/symptoms/deafness.dm`](../../code/datums/diseases/advance/symptoms/deafness.dm#L58) — Тело 1
- [`diseases/advance/symptoms/fire.dm`](../../code/datums/diseases/advance/symptoms/fire.dm#L62) — Тело 4
- [`diseases/chronic_illness.dm`](../../code/datums/diseases/chronic_illness.dm#L7) — Биотип 1
- [`diseases/crabcancer.dm`](../../code/datums/diseases/crabcancer.dm#L48) — Тело 1
- [`diseases/magnitis.dm`](../../code/datums/diseases/magnitis.dm#L13) — Биотип 1
- [`diseases/parrotpossession.dm`](../../code/datums/diseases/parrotpossession.dm#L14) — Биотип 1
- [`diseases/transformation.dm`](../../code/datums/diseases/transformation.dm#L176) — Биотип 1
- [`dna.dm`](../../code/datums/dna.dm#L695) — Тело 5
- [`mood_events/generic_negative_events.dm`](../../code/datums/mood_events/generic_negative_events.dm#L132) — Тело 1
- [`outfit.dm`](../../code/datums/outfit.dm#L263) — Тело 2
- [`station_traits/negative_traits.dm`](../../code/datums/station_traits/negative_traits.dm#L97) — Тело 1
- [`status_effects/buffs.dm`](../../code/datums/status_effects/buffs.dm#L447) — Тело 1, Деталь 1
- [`status_effects/debuffs.dm`](../../code/datums/status_effects/debuffs.dm#L1578) — Деталь 1
- [`wounds/bones.dm`](../../code/datums/wounds/bones.dm#L168) — Деталь 12
- [`wounds/burns.dm`](../../code/datums/wounds/burns.dm#L413) — Деталь 4
- [`wounds/pierce.dm`](../../code/datums/wounds/pierce.dm#L38) — Тело 11, Деталь 3
- [`wounds/slash.dm`](../../code/datums/wounds/slash.dm#L154) — Тело 6, Деталь 3

</details>

<details>
<summary>code/game · 29</summary>

- [`gamemodes/dynamic/dynamic_rulesets_latejoin.dm`](../../code/game/gamemodes/dynamic/dynamic_rulesets_latejoin.dm#L260) — Тело 1
- [`gamemodes/dynamic/dynamic_rulesets_midround.dm`](../../code/game/gamemodes/dynamic/dynamic_rulesets_midround.dm#L526) — Тело 1
- [`gamemodes/dynamic/dynamic_rulesets_roundstart.dm`](../../code/game/gamemodes/dynamic/dynamic_rulesets_roundstart.dm#L85) — Тело 1
- [`machinery/Sleeper.dm`](../../code/game/machinery/Sleeper.dm#L232) — Тело 1
- [`machinery/aug_manipulator.dm`](../../code/game/machinery/aug_manipulator.dm#L82) — Деталь 1
- [`machinery/computer/Operating.dm`](../../code/game/machinery/computer/Operating.dm#L131) — Тело 1, Узел 1
- [`machinery/computer/cloning.dm`](../../code/game/machinery/computer/cloning.dm#L532) — Тело 1
- [`machinery/computer/dna_console.dm`](../../code/game/machinery/computer/dna_console.dm#L1724) — Тело 1
- [`machinery/doors/door.dm`](../../code/game/machinery/doors/door.dm#L423) — Тело 1
- [`machinery/harvester.dm`](../../code/game/machinery/harvester.dm#L125) — Тело 1
- [`machinery/rechargestation.dm`](../../code/game/machinery/rechargestation.dm#L108) — Тело 2
- [`machinery/synth_constructor.dm`](../../code/game/machinery/synth_constructor.dm#L3) — Вид 2, Узел 120
- [`machinery/transformer.dm`](../../code/game/machinery/transformer.dm#L90) — Тело 1
- [`objects/effects/spawners/gibspawner.dm`](../../code/game/objects/effects/spawners/gibspawner.dm#L169) — Вид 1
- [`objects/items/circuitboards/machine_circuitboards.dm`](../../code/game/objects/items/circuitboards/machine_circuitboards.dm#L920) — Узел 2
- [`objects/items/defib.dm`](../../code/game/objects/items/defib.dm#L510) — Тело 4, Узел 3
- [`objects/items/devices/dogborg_sleeper.dm`](../../code/game/objects/items/devices/dogborg_sleeper.dm#L275) — Тело 1
- [`objects/items/devices/radio/radio.dm`](../../code/game/objects/items/devices/radio/radio.dm#L539) — Узел 1
- [`objects/items/devices/scanners.dm`](../../code/game/objects/items/devices/scanners.dm#L432) — Тело 10, Деталь 7, Узел 8
- [`objects/items/dna_injector.dm`](../../code/game/objects/items/dna_injector.dm#L41) — Тело 3
- [`objects/items/stacks/medical.dm`](../../code/game/objects/items/stacks/medical.dm#L931) — Деталь 2
- [`objects/items/stacks/tape.dm`](../../code/game/objects/items/stacks/tape.dm#L135) — Деталь 1
- [`objects/items/storage/book.dm`](../../code/game/objects/items/storage/book.dm#L106) — Деталь 1
- [`objects/items/storage/boxes.dm`](../../code/game/objects/items/storage/boxes.dm#L119) — Тело 1
- [`objects/items/tools/weldingtool.dm`](../../code/game/objects/items/tools/weldingtool.dm#L140) — Тело 2, Деталь 2
- [`objects/structures/kitchen_spike.dm`](../../code/game/objects/structures/kitchen_spike.dm#L79) — Тело 2
- [`objects/structures/mirror.dm`](../../code/game/objects/structures/mirror.dm#L118) — Вид 1
- [`objects/structures/morgue.dm`](../../code/game/objects/structures/morgue.dm#L286) — Тело 2
- [`objects/structures/watercloset.dm`](../../code/game/objects/structures/watercloset.dm#L445) — Тело 1, Узел 1

</details>

<details>
<summary>code/modules/admin · 1</summary>

- [`verbs/one_click_antag.dm`](../../code/modules/admin/verbs/one_click_antag.dm#L136) — Тело 1

</details>

<details>
<summary>code/modules/antagonists · 16</summary>

- [`abductor/equipment/abduction_surgery.dm`](../../code/modules/antagonists/abductor/equipment/abduction_surgery.dm#L23) — Деталь 1
- [`abductor/equipment/gland.dm`](../../code/modules/antagonists/abductor/equipment/gland.dm#L6) — Деталь 1
- [`abductor/equipment/glands/heal.dm`](../../code/modules/antagonists/abductor/equipment/glands/heal.dm#L42) — Деталь 3
- [`blob/blob/blobstrains/blazing_oil.dm`](../../code/modules/antagonists/blob/blob/blobstrains/blazing_oil.dm#L41) — Тело 1
- [`bloodsucker/bloodsucker_life.dm`](../../code/modules/antagonists/bloodsucker/bloodsucker_life.dm#L126) — Деталь 1
- [`bloodsucker/objects/bloodsucker_crypt.dm`](../../code/modules/antagonists/bloodsucker/objects/bloodsucker_crypt.dm#L389) — Тело 1
- [`bloodsucker/powers/feed.dm`](../../code/modules/antagonists/bloodsucker/powers/feed.dm#L254) — Тело 1
- [`changeling/changeling.dm`](../../code/modules/antagonists/changeling/changeling.dm#L300) — Тело 1
- [`changeling/powers/tiny_prick.dm`](../../code/modules/antagonists/changeling/powers/tiny_prick.dm#L53) — Тело 1
- [`clockcult/clock_items/wraith_spectacles.dm`](../../code/modules/antagonists/clockcult/clock_items/wraith_spectacles.dm#L54) — Тело 1
- [`clockcult/clock_scriptures/scripture_scripts.dm`](../../code/modules/antagonists/clockcult/clock_scriptures/scripture_scripts.dm#L317) — Тело 1
- [`eldritch_cult/eldritch_monster_antag.dm`](../../code/modules/antagonists/eldritch_cult/eldritch_monster_antag.dm#L17) — Тело 1
- [`fugitive/fugitive_outfits.dm`](../../code/modules/antagonists/fugitive/fugitive_outfits.dm#L170) — Вид 1
- [`swarmer/swarmer_structures/analyzer.dm`](../../code/modules/antagonists/swarmer/swarmer_structures/analyzer.dm#L137) — Тело 1, Деталь 2
- [`traitor/equipment/Malf_Modules.dm`](../../code/modules/antagonists/traitor/equipment/Malf_Modules.dm#L529) — Тело 1, Вид 3, Биотип 1
- [`zombie/equipment/items.dm`](../../code/modules/antagonists/zombie/equipment/items.dm#L59) — Тело 1

</details>

<details>
<summary>code/modules/atmospherics · 1</summary>

- [`machinery/components/gas_recipe_machines/crystallizer_extra_items.dm`](../../code/modules/atmospherics/machinery/components/gas_recipe_machines/crystallizer_extra_items.dm#L366) — Тело 1

</details>

<details>
<summary>code/modules/awaymissions · 3</summary>

- [`capture_the_flag.dm`](../../code/modules/awaymissions/capture_the_flag.dm#L274) — Вид 1
- [`corpse.dm`](../../code/modules/awaymissions/corpse.dm#L297) — Тело 1
- [`mission_code/snowdin.dm`](../../code/modules/awaymissions/mission_code/snowdin.dm#L202) — Тело 1, Вид 1, Деталь 1

</details>

<details>
<summary>code/modules/bitrunning · 1</summary>

- [`antagonists/antagonists.dm`](../../code/modules/bitrunning/antagonists/antagonists.dm#L203) — Биотип 1

</details>

<details>
<summary>code/modules/client · 1</summary>

- [`preferences.dm`](../../code/modules/client/preferences.dm#L1006) — Деталь 3

</details>

<details>
<summary>code/modules/clothing · 2</summary>

- [`shoes/_shoes.dm`](../../code/modules/clothing/shoes/_shoes.dm#L227) — Тело 1
- [`shoes/magboots.dm`](../../code/modules/clothing/shoes/magboots.dm#L102) — Тело 1

</details>

<details>
<summary>code/modules/events · 3</summary>

- [`electrical_storm.dm`](../../code/modules/events/electrical_storm.dm#L62) — Тело 1, Узел 2
- [`ion_storm.dm`](../../code/modules/events/ion_storm.dm#L134) — Тело 1, Узел 1
- [`station_incidents.dm`](../../code/modules/events/station_incidents.dm#L494) — Тело 1

</details>

<details>
<summary>code/modules/food_and_drinks · 2</summary>

- [`food/snacks_meat.dm`](../../code/modules/food_and_drinks/food/snacks_meat.dm#L463) — Тело 1
- [`food/snacks_pie.dm`](../../code/modules/food_and_drinks/food/snacks_pie.dm#L85) — Тело 1

</details>

<details>
<summary>code/modules/jobs · 1</summary>

- [`job_types/cargo/shaft_miner.dm`](../../code/modules/jobs/job_types/cargo/shaft_miner.dm#L80) — Тело 1

</details>

<details>
<summary>code/modules/mining · 1</summary>

- [`lavaland/necropolis_chests.dm`](../../code/modules/mining/lavaland/necropolis_chests.dm#L734) — Тело 1

</details>

<details>
<summary>code/modules/mob · 52</summary>

- [`dead/new_player/sprite_accessories/alienpeople.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/alienpeople.dm#L122) — Вид 2, Деталь 1
- [`dead/new_player/sprite_accessories/body_markings.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/body_markings.dm#L244) — Вид 1
- [`dead/new_player/sprite_accessories/ears.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/ears.dm#L9) — Деталь 2
- [`dead/new_player/sprite_accessories/frills.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/frills.dm#L8) — Деталь 1
- [`dead/new_player/sprite_accessories/horns.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/horns.dm#L10) — Деталь 1
- [`dead/new_player/sprite_accessories/legs_and_taurs.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/legs_and_taurs.dm#L55) — Тело 1
- [`dead/new_player/sprite_accessories/snouts.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/snouts.dm#L9) — Деталь 2
- [`dead/new_player/sprite_accessories/tails.dm`](../../code/modules/mob/dead/new_player/sprite_accessories/tails.dm#L99) — Вид 1
- [`living/attack_effects.dm`](../../code/modules/mob/living/attack_effects.dm#L19) — Деталь 2
- [`living/blood.dm`](../../code/modules/mob/living/blood.dm#L56) — Тело 2
- [`living/bloodcrawl.dm`](../../code/modules/mob/living/bloodcrawl.dm#L104) — Тело 1
- [`living/brain/brain_item.dm`](../../code/modules/mob/living/brain/brain_item.dm#L339) — Узел 1
- [`living/carbon/alien/special/facehugger.dm`](../../code/modules/mob/living/carbon/alien/special/facehugger.dm#L136) — Тело 1, Деталь 1
- [`living/carbon/carbon.dm`](../../code/modules/mob/living/carbon/carbon.dm#L78) — Тело 1, Деталь 3
- [`living/carbon/carbon_defense.dm`](../../code/modules/mob/living/carbon/carbon_defense.dm#L209) — Тело 8, Деталь 1, Узел 2
- [`living/carbon/damage_procs.dm`](../../code/modules/mob/living/carbon/damage_procs.dm#L108) — Узел 1
- [`living/carbon/handle_corruption.dm`](../../code/modules/mob/living/carbon/handle_corruption.dm#L24) — Тело 1, Узел 3
- [`living/carbon/human/emote.dm`](../../code/modules/mob/living/carbon/human/emote.dm#L14) — Тело 1
- [`living/carbon/human/examine.dm`](../../code/modules/mob/living/carbon/human/examine.dm#L318) — Тело 4, Деталь 2, Узел 10
- [`living/carbon/human/human.dm`](../../code/modules/mob/living/carbon/human/human.dm#L1040) — Тело 6, Вид 4, Узел 42
- [`living/carbon/human/human_defense.dm`](../../code/modules/mob/living/carbon/human/human_defense.dm#L406) — Тело 5, Деталь 1, Узел 8
- [`living/carbon/human/human_defines.dm`](../../code/modules/mob/living/carbon/human/human_defines.dm#L15) — Узел 4
- [`living/carbon/human/inventory.dm`](../../code/modules/mob/living/carbon/human/inventory.dm#L395) — Вид 1
- [`living/carbon/human/life.dm`](../../code/modules/mob/living/carbon/human/life.dm#L35) — Тело 5, Узел 1
- [`living/carbon/human/say.dm`](../../code/modules/mob/living/carbon/human/say.dm#L73) — Тело 2, Узел 4
- [`living/carbon/human/species.dm`](../../code/modules/mob/living/carbon/human/species.dm#L500) — Тело 12, Деталь 8, Биотип 1, Узел 4
- [`living/carbon/human/species_types/android.dm`](../../code/modules/mob/living/carbon/human/species_types/android.dm#L1) — Тело 1, Вид 6, Деталь 1, Биотип 1
- [`living/carbon/human/species_types/anthropomorph.dm`](../../code/modules/mob/living/carbon/human/species_types/anthropomorph.dm#L24) — Тело 1, Вид 5, Деталь 1, Биотип 1, Узел 9
- [`living/carbon/human/species_types/golems.dm`](../../code/modules/mob/living/carbon/human/species_types/golems.dm#L629) — Деталь 2, Биотип 4
- [`living/carbon/human/species_types/ipc.dm`](../../code/modules/mob/living/carbon/human/species_types/ipc.dm#L5) — Тело 4, Вид 7, Деталь 2, Биотип 1, Узел 55
- [`living/carbon/human/species_types/synthliz.dm`](../../code/modules/mob/living/carbon/human/species_types/synthliz.dm#L1) — Тело 1, Вид 5, Деталь 1, Биотип 1, Узел 9
- [`living/carbon/human/species_types/synths.dm`](../../code/modules/mob/living/carbon/human/species_types/synths.dm#L1) — Вид 14, Биотип 1
- [`living/carbon/human/status_procs.dm`](../../code/modules/mob/living/carbon/human/status_procs.dm#L34) — Тело 1
- [`living/carbon/life.dm`](../../code/modules/mob/living/carbon/life.dm#L554) — Тело 4, Вид 1, Деталь 2, Узел 7
- [`living/damage_procs.dm`](../../code/modules/mob/living/damage_procs.dm#L210) — Тело 3, Узел 3
- [`living/death.dm`](../../code/modules/mob/living/death.dm#L30) — Биотип 1
- [`living/emote.dm`](../../code/modules/mob/living/emote.dm#L10) — Тело 1
- [`living/living.dm`](../../code/modules/mob/living/living.dm#L857) — Тело 1, Деталь 1
- [`living/say.dm`](../../code/modules/mob/living/say.dm#L404) — Тело 5
- [`living/silicon/robot/emote.dm`](../../code/modules/mob/living/silicon/robot/emote.dm#L11) — Тело 1
- [`living/silicon/silicon.dm`](../../code/modules/mob/living/silicon/silicon.dm#L12) — Биотип 1
- [`living/simple_animal/bot/bot.dm`](../../code/modules/mob/living/simple_animal/bot/bot.dm#L8) — Биотип 1
- [`living/simple_animal/bot/cleanbot.dm`](../../code/modules/mob/living/simple_animal/bot/cleanbot.dm#L597) — Тело 1
- [`living/simple_animal/bot/medbot.dm`](../../code/modules/mob/living/simple_animal/bot/medbot.dm#L589) — Тело 1
- [`living/simple_animal/friendly/drone/_drone.dm`](../../code/modules/mob/living/simple_animal/friendly/drone/_drone.dm#L37) — Биотип 1
- [`living/simple_animal/friendly/fox.dm`](../../code/modules/mob/living/simple_animal/friendly/fox.dm#L49) — Биотип 1
- [`living/simple_animal/hostile/cat_butcher.dm`](../../code/modules/mob/living/simple_animal/hostile/cat_butcher.dm#L53) — Вид 1
- [`living/simple_animal/hostile/hivebot.dm`](../../code/modules/mob/living/simple_animal/hostile/hivebot.dm#L13) — Биотип 1
- [`living/simple_animal/hostile/syndicate.dm`](../../code/modules/mob/living/simple_animal/hostile/syndicate.dm#L593) — Биотип 1
- [`living/simple_animal/slime/life.dm`](../../code/modules/mob/living/simple_animal/slime/life.dm#L172) — Тело 1
- [`living/taste.dm`](../../code/modules/mob/living/taste.dm#L48) — Тело 1
- [`mob_helpers.dm`](../../code/modules/mob/mob_helpers.dm#L524) — Деталь 1

</details>

<details>
<summary>code/modules/mod · 9</summary>

- [`_mod_misc/mod_misc_procs.dm`](../../code/modules/mod/_mod_misc/mod_misc_procs.dm#L243) — Вид 1
- [`modules/modules_springlock.dm`](../../code/modules/mod/modules/modules_springlock.dm#L168) — Тело 4
- [`protean/protean_actions.dm`](../../code/modules/mod/protean/protean_actions.dm#L11) — Вид 3
- [`protean/protean_brain.dm`](../../code/modules/mod/protean/protean_brain.dm#L10) — Вид 1, Деталь 2
- [`protean/protean_forms.dm`](../../code/modules/mod/protean/protean_forms.dm#L1) — Вид 8
- [`protean/protean_integration.dm`](../../code/modules/mod/protean/protean_integration.dm#L54) — Вид 2
- [`protean/protean_limbs.dm`](../../code/modules/mod/protean/protean_limbs.dm#L16) — Деталь 1
- [`protean/protean_organs.dm`](../../code/modules/mod/protean/protean_organs.dm#L6) — Деталь 11, Узел 5
- [`protean/protean_species.dm`](../../code/modules/mod/protean/protean_species.dm#L1) — Тело 1, Вид 16, Деталь 2, Биотип 1

</details>

<details>
<summary>code/modules/pool · 1</summary>

- [`pool_main.dm`](../../code/modules/pool/pool_main.dm#L73) — Тело 1, Узел 1

</details>

<details>
<summary>code/modules/power · 1</summary>

- [`cable.dm`](../../code/modules/power/cable.dm#L571) — Деталь 2

</details>

<details>
<summary>code/modules/projectiles · 2</summary>

- [`projectile.dm`](../../code/modules/projectiles/projectile.dm#L331) — Деталь 1
- [`projectile/beams.dm`](../../code/modules/projectiles/projectile/beams.dm#L180) — Тело 1

</details>

<details>
<summary>code/modules/reagents · 5</summary>

- [`chemistry/machinery/chem_master.dm`](../../code/modules/reagents/chemistry/machinery/chem_master.dm#L449) — Узел 2
- [`chemistry/reagents.dm`](../../code/modules/reagents/chemistry/reagents.dm#L55) — Узел 1
- [`chemistry/reagents/food_reagents.dm`](../../code/modules/reagents/chemistry/reagents/food_reagents.dm#L384) — Тело 1
- [`chemistry/reagents/medicine_reagents.dm`](../../code/modules/reagents/chemistry/reagents/medicine_reagents.dm#L2063) — Тело 4, Узел 2
- [`chemistry/reagents/other_reagents.dm`](../../code/modules/reagents/chemistry/reagents/other_reagents.dm#L64) — Тело 3, Вид 1, Деталь 2, Узел 2

</details>

<details>
<summary>code/modules/research · 5</summary>

- [`designs/machine_desings/machine_designs_sci.dm`](../../code/modules/research/designs/machine_desings/machine_designs_sci.dm#L173) — Узел 3
- [`designs/mechfabricator_designs.dm`](../../code/modules/research/designs/mechfabricator_designs.dm#L54) — Узел 9
- [`nanites/nanite_programs/healing.dm`](../../code/modules/research/nanites/nanite_programs/healing.dm#L85) — Деталь 2, Биотип 2, Узел 2
- [`techweb/nodes/robotics_nodes.dm`](../../code/modules/research/techweb/nodes/robotics_nodes.dm#L53) — Узел 1
- [`xenobiology/crossbreeding/_status_effects.dm`](../../code/modules/research/xenobiology/crossbreeding/_status_effects.dm#L521) — Тело 1

</details>

<details>
<summary>code/modules/ruins · 1</summary>

- [`objects_and_mobs/sin_ruins.dm`](../../code/modules/ruins/objects_and_mobs/sin_ruins.dm#L19) — Тело 1, Узел 1

</details>

<details>
<summary>code/modules/spells · 1</summary>

- [`spell_types/godhand.dm`](../../code/modules/spells/spell_types/godhand.dm#L129) — Тело 1

</details>

<details>
<summary>code/modules/surgery · 40</summary>

- [`advanced/robot_brainwashing.dm`](../../code/modules/surgery/advanced/robot_brainwashing.dm#L5) — Деталь 1
- [`bodyparts/_bodyparts.dm`](../../code/modules/surgery/bodyparts/_bodyparts.dm#L128) — Тело 3, Вид 2, Деталь 14
- [`bodyparts/dismemberment.dm`](../../code/modules/surgery/bodyparts/dismemberment.dm#L480) — Деталь 2
- [`bodyparts/head.dm`](../../code/modules/surgery/bodyparts/head.dm#L71) — Деталь 3
- [`bodyparts/helpers.dm`](../../code/modules/surgery/bodyparts/helpers.dm#L248) — Деталь 4
- [`bodyparts/naga_tail.dm`](../../code/modules/surgery/bodyparts/naga_tail.dm#L305) — Деталь 3
- [`bodyparts/parts.dm`](../../code/modules/surgery/bodyparts/parts.dm#L97) — Тело 4
- [`bodyparts/robot_bodyparts.dm`](../../code/modules/surgery/bodyparts/robot_bodyparts.dm#L21) — Деталь 6
- [`bone_mending.dm`](../../code/modules/surgery/bone_mending.dm#L22) — Деталь 2
- [`brain_surgery.dm`](../../code/modules/surgery/brain_surgery.dm#L32) — Узел 1
- [`burn_dressing.dm`](../../code/modules/surgery/burn_dressing.dm#L24) — Деталь 2
- [`emergency_reboot.dm`](../../code/modules/surgery/emergency_reboot.dm#L18) — Тело 2, Деталь 1, Узел 1
- [`helpers.dm`](../../code/modules/surgery/helpers.dm#L25) — Деталь 9
- [`implant_removal.dm`](../../code/modules/surgery/implant_removal.dm#L71) — Деталь 1
- [`limb_augmentation.dm`](../../code/modules/surgery/limb_augmentation.dm#L16) — Деталь 4
- [`mechanic_steps.dm`](../../code/modules/surgery/mechanic_steps.dm#L198) — Деталь 1
- [`organ_manipulation.dm`](../../code/modules/surgery/organ_manipulation.dm#L53) — Деталь 1
- [`organs/augments_arms.dm`](../../code/modules/surgery/organs/augments_arms.dm#L5) — Тело 3, Деталь 1, Узел 4
- [`organs/augments_internal.dm`](../../code/modules/surgery/organs/augments_internal.dm#L6) — Тело 1, Деталь 2, Узел 1
- [`organs/augments_legs.dm`](../../code/modules/surgery/organs/augments_legs.dm#L10) — Деталь 1
- [`organs/ears.dm`](../../code/modules/surgery/organs/ears.dm#L129) — Тело 1, Деталь 3, Узел 2
- [`organs/eyes.dm`](../../code/modules/surgery/organs/eyes.dm#L196) — Тело 1, Деталь 4, Узел 2
- [`organs/heart.dm`](../../code/modules/surgery/organs/heart.dm#L32) — Тело 4, Деталь 7, Узел 2
- [`organs/liver.dm`](../../code/modules/surgery/organs/liver.dm#L100) — Тело 1, Деталь 4, Узел 2
- [`organs/lungs.dm`](../../code/modules/surgery/organs/lungs.dm#L533) — Тело 3, Деталь 4, Узел 9
- [`organs/organ_internal.dm`](../../code/modules/surgery/organs/organ_internal.dm#L83) — Деталь 6
- [`organs/parasites.dm`](../../code/modules/surgery/organs/parasites.dm#L28) — Тело 1
- [`organs/stomach.dm`](../../code/modules/surgery/organs/stomach.dm#L105) — Тело 1, Деталь 4, Узел 11
- [`organs/synthetic_radio.dm`](../../code/modules/surgery/organs/synthetic_radio.dm#L1) — Деталь 4, Узел 11
- [`organs/tongue.dm`](../../code/modules/surgery/organs/tongue.dm#L322) — Деталь 3, Узел 1
- [`prosthetic_replacement.dm`](../../code/modules/surgery/prosthetic_replacement.dm#L14) — Тело 2, Деталь 2
- [`purge_corruption.dm`](../../code/modules/surgery/purge_corruption.dm#L26) — Тело 3, Деталь 1, Узел 2
- [`remove_embedded_object.dm`](../../code/modules/surgery/remove_embedded_object.dm#L10) — Деталь 1
- [`repair_puncture.dm`](../../code/modules/surgery/repair_puncture.dm#L22) — Деталь 1
- [`robot_brain_surgery.dm`](../../code/modules/surgery/robot_brain_surgery.dm#L25) — Узел 1
- [`robot_ear_surgery.dm`](../../code/modules/surgery/robot_ear_surgery.dm#L5) — Деталь 1
- [`robot_eye_surgery.dm`](../../code/modules/surgery/robot_eye_surgery.dm#L7) — Деталь 1
- [`robot_healing.dm`](../../code/modules/surgery/robot_healing.dm#L69) — Деталь 1
- [`surgery_step.dm`](../../code/modules/surgery/surgery_step.dm#L88) — Тело 5, Узел 3
- [`synthetic_radio_surgery.dm`](../../code/modules/surgery/synthetic_radio_surgery.dm#L5) — Деталь 2, Узел 1

</details>

<details>
<summary>code/modules/vore · 1</summary>

- [`eating/bellymodes.dm`](../../code/modules/vore/eating/bellymodes.dm#L242) — Тело 1

</details>

<details>
<summary>modular_bluemoon · 55</summary>

- [`code/datums/mutations/mutation_traits.dm`](../../modular_bluemoon/code/datums/mutations/mutation_traits.dm#L1381) — Биотип 1
- [`code/datums/station_traits/radiation_contamination.dm`](../../modular_bluemoon/code/datums/station_traits/radiation_contamination.dm#L158) — Тело 1
- [`code/datums/traits/good/coolant_generator.dm`](../../modular_bluemoon/code/datums/traits/good/coolant_generator.dm#L13) — Тело 3
- [`code/datums/traits/good/powersaving_quirk.dm`](../../modular_bluemoon/code/datums/traits/good/powersaving_quirk.dm#L8) — Тело 3, Узел 1
- [`code/datums/traits/good/restorative_nanobots_quirk.dm`](../../modular_bluemoon/code/datums/traits/good/restorative_nanobots_quirk.dm#L63) — Тело 1
- [`code/datums/traits/good/syscleaner_quirk.dm`](../../modular_bluemoon/code/datums/traits/good/syscleaner_quirk.dm#L18) — Тело 1, Узел 2
- [`code/datums/traits/negative/emp_vulnerability.dm`](../../modular_bluemoon/code/datums/traits/negative/emp_vulnerability.dm#L8) — Тело 1, Узел 1
- [`code/datums/traits/negative/maintenance_quirk.dm`](../../modular_bluemoon/code/datums/traits/negative/maintenance_quirk.dm#L7) — Тело 1, Узел 1
- [`code/datums/traits/negative/water_vulnerability.dm`](../../modular_bluemoon/code/datums/traits/negative/water_vulnerability.dm#L8) — Тело 2, Узел 3
- [`code/datums/traits/neutral/biogenerator_quirk.dm`](../../modular_bluemoon/code/datums/traits/neutral/biogenerator_quirk.dm#L11) — Тело 3, Узел 5
- [`code/datums/traits/neutral/powersharing.dm`](../../modular_bluemoon/code/datums/traits/neutral/powersharing.dm#L8) — Тело 3, Узел 1
- [`code/game/objects/items/melee/backstab_knives.dm`](../../modular_bluemoon/code/game/objects/items/melee/backstab_knives.dm#L228) — Тело 1
- [`code/modules/admin/verbs/one_click_antag.dm`](../../modular_bluemoon/code/modules/admin/verbs/one_click_antag.dm#L20) — Тело 1
- [`code/modules/antag_training_hk47.dm`](../../modular_bluemoon/code/modules/antag_training_hk47.dm#L46) — Вид 2, Деталь 1
- [`code/modules/antagonists/blood_brothers/surgery.dm`](../../modular_bluemoon/code/modules/antagonists/blood_brothers/surgery.dm#L16) — Деталь 1
- [`code/modules/antagonists/heretic/combat_resources.dm`](../../modular_bluemoon/code/modules/antagonists/heretic/combat_resources.dm#L102) — Тело 1, Узел 1
- [`code/modules/antagonists/heretic/dusk_covenant.dm`](../../modular_bluemoon/code/modules/antagonists/heretic/dusk_covenant.dm#L75) — Тело 1, Узел 1
- [`code/modules/antagonists/heretic/flesh.dm`](../../modular_bluemoon/code/modules/antagonists/heretic/flesh.dm#L314) — Деталь 1
- [`code/modules/antagonists/heretic/plague_abilities.dm`](../../modular_bluemoon/code/modules/antagonists/heretic/plague_abilities.dm#L18) — Тело 1, Узел 1
- [`code/modules/antagonists/malf_custom/malf_custom.dm`](../../modular_bluemoon/code/modules/antagonists/malf_custom/malf_custom.dm#L333) — Тело 2, Вид 1
- [`code/modules/awaymissions/blackmesa/mobs/mesa_helicopter_boss.dm`](../../modular_bluemoon/code/modules/awaymissions/blackmesa/mobs/mesa_helicopter_boss.dm#L125) — Биотип 2
- [`code/modules/client/hair_paint_round.dm`](../../modular_bluemoon/code/modules/client/hair_paint_round.dm#L47) — Деталь 1
- [`code/modules/events/minor_incidents/id_card_recall.dm`](../../modular_bluemoon/code/modules/events/minor_incidents/id_card_recall.dm#L48) — Тело 1
- [`code/modules/events/minor_incidents/sanitary_inspection.dm`](../../modular_bluemoon/code/modules/events/minor_incidents/sanitary_inspection.dm#L114) — Биотип 1
- [`code/modules/events/zombie_event.dm`](../../modular_bluemoon/code/modules/events/zombie_event.dm#L53) — Тело 1
- [`code/modules/hk_droids/body_render.dm`](../../modular_bluemoon/code/modules/hk_droids/body_render.dm#L1) — Вид 7
- [`code/modules/hk_droids/hk47_antag.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_antag.dm#L59) — Вид 1
- [`code/modules/hk_droids/hk47_disguise.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_disguise.dm#L14) — Вид 2
- [`code/modules/hk_droids/hk47_event.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_event.dm#L53) — Вид 1
- [`code/modules/hk_droids/hk47_finale.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_finale.dm#L152) — Вид 3
- [`code/modules/hk_droids/hk47_repair_kit.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_repair_kit.dm#L20) — Вид 2
- [`code/modules/hk_droids/hk47_shield.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_shield.dm#L26) — Вид 3
- [`code/modules/hk_droids/hk47_upgrades.dm`](../../modular_bluemoon/code/modules/hk_droids/hk47_upgrades.dm#L167) — Вид 2
- [`code/modules/hk_droids/hk50_ghost_servant.dm`](../../modular_bluemoon/code/modules/hk_droids/hk50_ghost_servant.dm#L30) — Вид 1
- [`code/modules/hk_droids/hk50_mob.dm`](../../modular_bluemoon/code/modules/hk_droids/hk50_mob.dm#L11) — Вид 2, Биотип 1
- [`code/modules/hk_droids/hk51_droid.dm`](../../modular_bluemoon/code/modules/hk_droids/hk51_droid.dm#L1) — Вид 12
- [`code/modules/hk_droids/hk51_frame.dm`](../../modular_bluemoon/code/modules/hk_droids/hk51_frame.dm#L197) — Вид 2
- [`code/modules/hk_droids/hk51_rivalry.dm`](../../modular_bluemoon/code/modules/hk_droids/hk51_rivalry.dm#L9) — Вид 1
- [`code/modules/hk_droids/hk_factory_props.dm`](../../modular_bluemoon/code/modules/hk_droids/hk_factory_props.dm#L130) — Вид 3
- [`code/modules/hk_droids/hk_voice.dm`](../../modular_bluemoon/code/modules/hk_droids/hk_voice.dm#L5) — Вид 5
- [`code/modules/hk_droids/reprogram_surgery.dm`](../../modular_bluemoon/code/modules/hk_droids/reprogram_surgery.dm#L9) — Вид 1, Деталь 1
- [`code/modules/hk_droids/rifle.dm`](../../modular_bluemoon/code/modules/hk_droids/rifle.dm#L26) — Вид 1
- [`code/modules/hk_droids/species.dm`](../../modular_bluemoon/code/modules/hk_droids/species.dm#L1) — Вид 19, Деталь 1, Узел 4
- [`code/modules/mail/mail_patterns/lewd.dm`](../../modular_bluemoon/code/modules/mail/mail_patterns/lewd.dm#L67) — Тело 2
- [`code/modules/mob/emotes.dm`](../../modular_bluemoon/code/modules/mob/emotes.dm#L245) — Вид 1
- [`code/modules/mob/grabbagmob.dm`](../../modular_bluemoon/code/modules/mob/grabbagmob.dm#L339) — Биотип 1
- [`code/modules/projectiles/projectile/bullets/sniper.dm`](../../modular_bluemoon/code/modules/projectiles/projectile/bullets/sniper.dm#L17) — Тело 1
- [`code/modules/reagents/chemistry/reagents/drink_synth.dm`](../../modular_bluemoon/code/modules/reagents/chemistry/reagents/drink_synth.dm#L14) — Тело 2, Вид 1, Узел 2
- [`code/modules/reagents/chemistry/reagents/medicine_reagents.dm`](../../modular_bluemoon/code/modules/reagents/chemistry/reagents/medicine_reagents.dm#L12) — Тело 4, Узел 2
- [`code/modules/surgery/amputation_robotic.dm`](../../modular_bluemoon/code/modules/surgery/amputation_robotic.dm#L10) — Деталь 1
- [`code/modules/surgery/robot_purge_reagents.dm`](../../modular_bluemoon/code/modules/surgery/robot_purge_reagents.dm#L8) — Тело 5, Деталь 6
- [`code/modules/transport/tram/tram_doors.dm`](../../modular_bluemoon/code/modules/transport/tram/tram_doors.dm#L165) — Тело 1
- [`diona/code/diona_species.dm`](../../modular_bluemoon/diona/code/diona_species.dm#L299) — Деталь 2
- [`kovac_shitcode/code/vox.dm`](../../modular_bluemoon/kovac_shitcode/code/vox.dm#L78) — Биотип 1
- [`modules/liquids/code/liquid_systems/liquid_effect.dm`](../../modular_bluemoon/modules/liquids/code/liquid_systems/liquid_effect.dm#L687) — Тело 1, Узел 1

</details>

<details>
<summary>modular_citadel · 4</summary>

- [`code/modules/mob/cit_emotes.dm`](../../modular_citadel/code/modules/mob/cit_emotes.dm#L53) — Вид 1
- [`code/modules/mob/living/carbon/human/human.dm`](../../modular_citadel/code/modules/mob/living/carbon/human/human.dm#L23) — Тело 1
- [`code/modules/reagents/chemistry/reagents/fermi_reagents.dm`](../../modular_citadel/code/modules/reagents/chemistry/reagents/fermi_reagents.dm#L217) — Тело 1, Узел 1
- [`code/modules/reagents/objects/items.dm`](../../modular_citadel/code/modules/reagents/objects/items.dm#L144) — Узел 2

</details>

<details>
<summary>modular_sand · 10</summary>

- [`code/datums/components/glory_kill.dm`](../../modular_sand/code/datums/components/glory_kill.dm#L104) — Биотип 1
- [`code/datums/diseases/advance/symptoms/species.dm`](../../modular_sand/code/datums/diseases/advance/symptoms/species.dm#L3) — Биотип 2
- [`code/game/machinery/autodoc.dm`](../../modular_sand/code/game/machinery/autodoc.dm#L82) — Тело 1
- [`code/modules/clothing/spacesuits/hardsuit.dm`](../../modular_sand/code/modules/clothing/spacesuits/hardsuit.dm#L114) — Тело 1
- [`code/modules/mob/living/carbon/human/species_types/android.dm`](../../modular_sand/code/modules/mob/living/carbon/human/species_types/android.dm#L2) — Вид 1
- [`code/modules/mob/living/carbon/human/species_types/anthropomorph.dm`](../../modular_sand/code/modules/mob/living/carbon/human/species_types/anthropomorph.dm#L1) — Вид 1
- [`code/modules/mob/living/carbon/human/species_types/ipc.dm`](../../modular_sand/code/modules/mob/living/carbon/human/species_types/ipc.dm#L1) — Вид 1
- [`code/modules/mob/living/carbon/human/species_types/spectrebot.dm`](../../modular_sand/code/modules/mob/living/carbon/human/species_types/spectrebot.dm#L1) — Вид 1
- [`code/modules/mob/living/carbon/human/species_types/synthliz.dm`](../../modular_sand/code/modules/mob/living/carbon/human/species_types/synthliz.dm#L1) — Вид 1
- [`code/modules/mob/living/simple_animal/hostile/megafauna/rogueprocess.dm`](../../modular_sand/code/modules/mob/living/simple_animal/hostile/megafauna/rogueprocess.dm#L17) — Биотип 2

</details>

<details>
<summary>modular_splurt · 14</summary>

- [`code/datums/traits/neutral_quirks/undead.dm`](../../modular_splurt/code/datums/traits/neutral_quirks/undead.dm#L20) — Биотип 1
- [`code/datums/traits/positive_quirks/bloodfledge.dm`](../../modular_splurt/code/datums/traits/positive_quirks/bloodfledge.dm#L41) — Биотип 1
- [`code/game/objects/structures/crates_lockers/crates.dm`](../../modular_splurt/code/game/objects/structures/crates_lockers/crates.dm#L29) — Биотип 1
- [`code/game/objects/structures/ghost_role_spawners.dm`](../../modular_splurt/code/game/objects/structures/ghost_role_spawners.dm#L80) — Тело 1
- [`code/modules/mob/living/brain/brain_item.dm`](../../modular_splurt/code/modules/mob/living/brain/brain_item.dm#L1) — Узел 1
- [`code/modules/mob/living/carbon/human/species_types/ipc.dm`](../../modular_splurt/code/modules/mob/living/carbon/human/species_types/ipc.dm#L1) — Вид 1
- [`code/modules/mob/living/carbon/human/species_types/spectrebot.dm`](../../modular_splurt/code/modules/mob/living/carbon/human/species_types/spectrebot.dm#L1) — Тело 1, Вид 5, Деталь 1, Биотип 1, Узел 7
- [`code/modules/mob/living/carbon/human/species_types/xenochimera.dm`](../../modular_splurt/code/modules/mob/living/carbon/human/species_types/xenochimera.dm#L261) — Деталь 1
- [`code/modules/surgery/organs/ears.dm`](../../modular_splurt/code/modules/surgery/organs/ears.dm#L1) — Узел 1
- [`code/modules/surgery/organs/eyes.dm`](../../modular_splurt/code/modules/surgery/organs/eyes.dm#L7) — Узел 1
- [`code/modules/surgery/organs/liver.dm`](../../modular_splurt/code/modules/surgery/organs/liver.dm#L1) — Узел 1
- [`code/modules/surgery/organs/lungs.dm`](../../modular_splurt/code/modules/surgery/organs/lungs.dm#L1) — Узел 1
- [`code/modules/surgery/organs/stomach.dm`](../../modular_splurt/code/modules/surgery/organs/stomach.dm#L1) — Узел 1
- [`code/modules/surgery/organs/tongue.dm`](../../modular_splurt/code/modules/surgery/organs/tongue.dm#L1) — Узел 1

</details>

<details>
<summary>Тесты · 36</summary>

- [`antag_training.dm`](../../code/modules/unit_tests/antag_training.dm#L65) — Деталь 1
- [`antag_training_crews.dm`](../../code/modules/unit_tests/antag_training_crews.dm#L147) — Вид 1
- [`antag_training_hk47.dm`](../../code/modules/unit_tests/antag_training_hk47.dm#L14) — Вид 3, Деталь 1
- [`blood_brothers_counterplay.dm`](../../code/modules/unit_tests/blood_brothers_counterplay.dm#L16) — Вид 4, Деталь 4
- [`bugreports_2026_11.dm`](../../code/modules/unit_tests/bugreports_2026_11.dm#L6) — Тело 1
- [`chat_speech_fx.dm`](../../code/modules/unit_tests/chat_speech_fx.dm#L37) — Тело 2
- [`doomsday_device.dm`](../../code/modules/unit_tests/doomsday_device.dm#L30) — Вид 1
- [`ghost_role_limbs.dm`](../../code/modules/unit_tests/ghost_role_limbs.dm#L26) — Вид 4, Деталь 12
- [`heretic_dusk_review_fix.dm`](../../code/modules/unit_tests/heretic_dusk_review_fix.dm#L44) — Тело 1
- [`heretic_gameplay.dm`](../../code/modules/unit_tests/heretic_gameplay.dm#L4) — Вид 6
- [`heretic_plague_ascension.dm`](../../code/modules/unit_tests/heretic_plague_ascension.dm#L33) — Деталь 1
- [`heretic_preparation.dm`](../../code/modules/unit_tests/heretic_preparation.dm#L183) — Вид 2
- [`heretic_spirit.dm`](../../code/modules/unit_tests/heretic_spirit.dm#L2233) — Биотип 1
- [`hk_droids_chassis.dm`](../../code/modules/unit_tests/hk_droids_chassis.dm#L8) — Тело 1, Вид 23
- [`hk_droids_emp.dm`](../../code/modules/unit_tests/hk_droids_emp.dm#L10) — Вид 8
- [`hk_droids_factory.dm`](../../code/modules/unit_tests/hk_droids_factory.dm#L171) — Вид 3
- [`hk_droids_hk47.dm`](../../code/modules/unit_tests/hk_droids_hk47.dm#L82) — Вид 4
- [`hk_droids_hk47_arsenal.dm`](../../code/modules/unit_tests/hk_droids_hk47_arsenal.dm#L17) — Вид 2
- [`hk_droids_hk47_status.dm`](../../code/modules/unit_tests/hk_droids_hk47_status.dm#L61) — Вид 10
- [`hk_droids_hk50.dm`](../../code/modules/unit_tests/hk_droids_hk50.dm#L96) — Вид 1
- [`hk_droids_hk50_servant.dm`](../../code/modules/unit_tests/hk_droids_hk50_servant.dm#L239) — Вид 2
- [`hk_droids_hk51.dm`](../../code/modules/unit_tests/hk_droids_hk51.dm#L669) — Вид 6
- [`hk_droids_loyalty.dm`](../../code/modules/unit_tests/hk_droids_loyalty.dm#L10) — Вид 5
- [`hk_droids_rifle.dm`](../../code/modules/unit_tests/hk_droids_rifle.dm#L16) — Вид 6
- [`hk_droids_terminal.dm`](../../code/modules/unit_tests/hk_droids_terminal.dm#L20) — Вид 3
- [`hk_droids_voice.dm`](../../code/modules/unit_tests/hk_droids_voice.dm#L31) — Вид 7
- [`medical_wounds.dm`](../../code/modules/unit_tests/medical_wounds.dm#L43) — Вид 3
- [`minor_incidents_paperwork.dm`](../../code/modules/unit_tests/minor_incidents_paperwork.dm#L401) — Тело 1
- [`pool_water_hazards.dm`](../../code/modules/unit_tests/pool_water_hazards.dm#L100) — Тело 1, Узел 1
- [`preferences_preview_performance.dm`](../../code/modules/unit_tests/preferences_preview_performance.dm#L50) — Деталь 1
- [`robotic_cable_healing.dm`](../../code/modules/unit_tests/robotic_cable_healing.dm#L3) — Вид 4, Деталь 1
- [`round_10137_review_fixes.dm`](../../code/modules/unit_tests/round_10137_review_fixes.dm#L157) — Деталь 1
- [`speech_manner.dm`](../../code/modules/unit_tests/speech_manner.dm#L290) — Тело 2
- [`supporting_tail.dm`](../../code/modules/unit_tests/supporting_tail.dm#L124) — Вид 2, Деталь 1
- [`terror_spider_venom.dm`](../../code/modules/unit_tests/terror_spider_venom.dm#L30) — Тело 3
- [`tgui_preview_caches.dm`](../../code/modules/unit_tests/tgui_preview_caches.dm#L14) — Узел 1

</details>
