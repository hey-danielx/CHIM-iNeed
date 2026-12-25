# CHIM-iNeed for CHIM

The CHIM version of CHIM-iNeed. The CHIM (Legacy) version in the repository root is unchanged.

CHIM support is **NPC-only**. The player is human and roleplays hunger or thirst in chat. Followers comment when iNeed says they need food or water and have none.

Follower Needs must be enabled in the iNeed MCM (`Default` or `Simulated`).

## What is in `chim4/`

| Path | What it does |
| --- | --- |
| `CHIM/Plugins/chim-ineed/plugin.json` | Manifest: settings, event types, hooks and the actions file |
| `CHIM/Plugins/chim-ineed/src/ChimINeedPlugin.php` | Server half: keeps each follower's need state, adds it to their prompt, writes the need comments |
| `CHIM/Plugins/chim-ineed/assets/actions.json` | The Eat Food and Drink Water actions |
| `Scripts/Source/_SNChimBridge.psc` | CHIM version of the bridge. Same functions as the CHIM (Legacy) one, so the patched iNeed scripts call it unchanged |
| `Scripts/Source/ChimINeedChim.psc` | Runs Eat Food and Drink Water in game |

## Triggers and markers

| Piece | When | What CHIM sees |
| --- | --- | --- |
| **Sticky marker** | NPC has no food or water | A `need_changed` event (`Lydia is hungry and has no food.`), stored on the NPC and shown in their prompt until they eat or drink |
| **First comment** | Marker is first set | NPC speaks one short in-character line |
| **Player talk** | You start a conversation while they are still needy | Mention chance setting (default 40%) |
| **Bored repeat** | Still needy after about 1 game hour | One short idle line about that need. The server marks the need again, so a need it missed still reaches the prompt. CHIM's own idle lines also get the need |
| **Clear** | They eat or drink | `Lydia is no longer hungry.` |
| **Nearby NPCs** | While the need lasts | A short actor fact, such as `Is hungry and has no food.` |

## How CHIM (Legacy) pieces map to CHIM

| CHIM (Legacy) | CHIM |
| --- | --- |
| `index.php` config page and `plugins.chim_ineed_settings` | Manifest settings, shown on Server Plugins and in CHIM menu > Plugins |
| `enabled` setting | The plugin's own on/off switch |
| `allow_eat_action`, `allow_drink_action` | The switches of the two actions in the Actions tab |
| `plugins.chim_ineed_actor_state` table and `chim_ineed` NPC plugin data | The NPC's plugin data (`npcData`), which follows saves |
| `preprocessing.php` parsing `infoaction` lines | `need_changed` event from `CHIM_API.SendContextEvent`, read in `game.event.recorded` |
| `context_pre.php`, `globals.php` and the actor profile line | The `chim_ineed` prompt section, plus `CHIM_API.SetActorState` for nearby NPCs |
| `requestMessageForActor` comments | `CHIM_API.RequestTurn`, answered in `plugin.turn.requested` |
| `CHIM/ineed_actions.csv` and `CHIM_CommandReceived` | `assets/actions.json` and `ChimINeedChim.OnChimAction` |
| `funcret` action results | `need_action` events |

## Differences

- The hunger and thirst instructions are added only while the NPC is hungry or thirsty, not to every prompt.
- A bored repeat is marked when it is asked for. When the game skips that turn (the player talks, or another line plays), the next try comes about one game hour later. CHIM (Legacy) checked first whether the follower was talking.
- Followers are matched by the actor the game sends. When the game cannot find the follower nearby, the server uses the NPC of that name, but only when no other NPC has it.
- The patched iNeed scripts pass only the follower's name when a need ends. When that follower is not near the player, the nearby-NPC fact for that need is cleared from every actor. Followers who still have the need set it again on their next update, about 15 game minutes later.
- The instructions say "eat or drink when those actions are available" instead of naming `Eat_Food` / `Drink_Water`, because the model sees CHIM's own action names.
- "If this NPC's profile or plugin state says they are hungry or thirsty" is now "If this NPC is hungry or thirsty", because the need is in the plugin's own prompt section, not the profile.
- "If they are no longer hungry or thirsty, drop that topic." is gone, because the instructions are only added while the need lasts.
- Two saves of the same follower's needs that overlap keep only the last one, because CHIM has no per-NPC check for plugin data. A bored repeat writes only when the stored need differs, so this is rare.

## Build

Compile both scripts against CHIM's `CHIM_API.psc`, iNeed's sources and `SkyrimPatch/Scripts/Source`. Do not ship `CHIM_API.pex`; CHIM ships it.

No release ships the compiled CHIM build yet. Until one does, install from the `chim4/` folder of this repository, as in the root README.

## Requirements

iNeed (`iNeed.esp`), SKSE, CHIM, and the patched iNeed scripts from `iNeed-CHIM-Patch.zip`.
