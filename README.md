# Dimensional Rift

A 2D top-down, turn-based RPG prototype. A portal opens over New York and pulls the
player into a multiverse collapse spanning **New York City**, the **Hidden Leaf
Village** and **Jujutsu High**. Pokémon-style exploration and collection, with the
combat systems of *Naruto*, *Jujutsu Kaisen* and *Marvel's Spider-Man*.

No build step, no dependencies. Plain HTML + ES modules.

```bash
npm start          # http://localhost:8080  (2D tutorial) and /web3d/rift3d.html (3D action build)
npm test           # combat-engine, 3D data-integrity and Roblox export tests (node --test)
npm run export:rpgmaker   # build/rpgmaker/*.json for an RPG Maker MZ project
npm run export:roblox     # roblox/src/shared/Data/*.luau from the 3D build (see roblox/README.md)
```

Controls: **Arrows / WASD** move · **Space / Enter / E** interact · **Tab** skill loadout.

## What's here

| Path | What it is |
| --- | --- |
| `src/combat/natures.js` | The Chakra Nature wheel (Fire > Wind > Lightning > Earth > Water > Fire). 2x on weakness, 0.5x on resistance. |
| `src/combat/skills.js` | Every Jutsu, Cursed Technique and Spider-Man gadget, all priced in **Spirit Energy**. `MAX_EQUIPPED_SKILLS = 4` (the Rule of Four). |
| `src/combat/status.js` | Crowd control: Rooted, Paralyzed, Webbed, Poisoned, Burned, Evasive (Sharingan / Spider-Sense), Shadow-Clone decoy, Guard; stat stages. |
| `src/combat/summons.js` | Summoning Contracts (Kuchiyose): Divine Dogs, Ninja Hounds, Gamabunta, Kurama, Mahoraga. Unlocked by beating the matching boss. |
| `src/combat/entities.js` | Roster: player, guest allies (Kakashi, Spider-Man, Gojo), enemies and bosses. Enemies carry an `absorbable` skill the player copies on defeat. |
| `src/combat/battle.js` | The turn engine: speed order, damage formula, matchup multipliers, statuses, guest follow-ups, summons, items, run, Mahoraga adaptation, power absorption. |
| `src/combat/loadout.js` | Learn / equip / unequip skills under the Rule of Four. |
| `src/game/` | The playable tutorial: overworld, dialogue, battle UI, skills menu, scene script. |
| `docs/DESIGN.md` | The full design: type chart, copy system, Spirit Energy, summons, Spider-Man HMs, status effects. |
| `docs/3D_ANIME_ARPG_GUIDE.md` | The 3D action-RPG track: UE5 architecture, cel-shaded lighting/post setup, VFX techniques, Unity HDRP appendix. |
| `unreal/` | UE5 C++ module: character, web-swing movement component, 4-slot ability manager, Spirit Energy, nature-weakness damage, Spider-Sense; cel-shade + outline HLSL; rendering config. |
| `unity/` | HDRP port of the web swing and ability loadout (C#). |
| `roblox/` | The Roblox rebuild: a Rojo project with the 3D build's data exported to Luau, the combat rules ported and tested under Lune, and a playable first slice (select, waves, 16 technique types, HUD, web-swing). See `roblox/README.md`. |
| `web3d/rift3d.html` | Playable 3D browser game (Three.js), with an original cast: 23 fighters, combos with block and parry, ten keepers across nine worlds, a tutorial, story, daily jobs and outfits. Keyboard, touch or gamepad. Open it via `npm start` at `/web3d/rift3d.html`. |
| `android/` | The 3D browser game as an Android app, with rooms for tablets on the same Wi-Fi. |
| `docs/TUTORIAL_SCRIPT.md` | The minute-by-minute opening (0–15 min) as implemented. |
| `tools/export-rpgmaker.js` | Converts skills, summons, enemies and the element chart into RPG Maker MZ data shapes. |
| `test/` | Engine tests, including a 50-seed replay of the tutorial fight. |

## Using the engine on its own

```js
import { createBattle, spawn, createRng, learnSkill } from './src/combat/index.js';

const player = spawn('player');
learnSkill(player, 'web_stun');
const battle = createBattle({ player, allies: [spawn('kakashi')], enemies: [spawn('cursed_toad')], rng: createRng(7) });

battle.act({ type: 'attack' });                 // barely scratches it
battle.act({ type: 'skill', skill: 'web_stun' }); // roots it, lowers DEF, Kakashi follows up with Chidori
battle.result; // { outcome: 'win', absorbed: ['acid_spit'], scrolls: [] }
```

Actions: `{type:'attack'}`, `{type:'skill', skill}`, `{type:'summon', summon}`, `{type:'item', item}`,
`{type:'guard'}`, `{type:'run'}`. Every `act()` resolves a full round and returns the events
(`move`, `damage`, `status`, `stage`, `dodge`, `follow-up`, `absorb`, `scroll`, `end`, ...) so any
front end can render them.
