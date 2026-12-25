<?php

/**
 * CHIM-iNeed for CHIM: the server half of the CHIM port of the CHIM (Legacy) plugin in this repository's root.
 *
 * NPC only. The game half (_SNChimBridge) reports when a follower runs out of food or water and when it eats or
 * drinks again. This plugin keeps that state on the NPC (npcData, so it follows saves), adds it to the follower's
 * prompt, and writes the short comment the game asks for when a need starts or an idle moment comes.
 */
declare(strict_types=1);

namespace ChimINeed;

use Chim\Lib\Logger;
use Chim\Managers\PluginManager\Api\Hooks;
use Chim\Managers\PluginManager\Api\Payload\ContextSectionsPayload;
use Chim\Managers\PluginManager\Api\Payload\GameEventRecordedEvent;
use Chim\Managers\PluginManager\Api\Payload\TurnRequestedPayload;
use Chim\Managers\PluginManager\Api\PluginContext;
use Chim\Managers\PluginManager\Api\PluginInterface;
use Chim\Managers\PluginManager\Api\PluginRegistrar;
use Chim\Managers\PluginManager\Api\TurnKind;

final class ChimINeedPlugin implements PluginInterface {
    // The context event the game half sends when a need starts or ends; plugin.json declares it.
    private const NEED_EVENT = 'plugin.chim-ineed.need_changed';
    private const NEEDS = ['hungry', 'thirsty'];

    private const INSTRUCTIONS = [
        "This speaker is an NPC. The player is a human and will roleplay their own hunger or thirst; do not invent player need status.",
        "If this NPC is hungry or thirsty, treat that as current until it is cleared.",
        "They may comment briefly in character, ask for food or water, or eat or drink when those actions are available.",
        "Never mention iNeed, meters, factions, or other game mechanics.",
    ];

    /**
     * Attaches every handler. register() runs once per PHP process and must not read the database.
     */
    public function register(PluginRegistrar $registrar): void {
        $context = $registrar->context();

        $registrar->on(Hooks::GAME_EVENT_RECORDED, fn (GameEventRecordedEvent $event) => $this->recordNeed($context, $event));
        $registrar->promptSection('chim_ineed', fn (ContextSectionsPayload $turn): array => $this->sectionLines($context, $turn));
        $registrar->filter(Hooks::PLUGIN_TURN_REQUESTED, fn (TurnRequestedPayload $turn) => $this->answerTurn($turn));
    }

    /**
     * Stores the follower's need state from a need_changed event. Runs later in the plugin-events worker, at
     * least once per event, so an older event never overwrites a newer one.
     */
    private function recordNeed(PluginContext $context, GameEventRecordedEvent $event): void {
        if ($event->eventType !== self::NEED_EVENT) {
            return;
        }
        $need = (string) ($event->payload['need'] ?? '');
        if (!in_array($need, self::NEEDS, true)) {
            return;
        }
        $characterId = $this->followerId($context, $event);
        if ($characterId === null) {
            $context->log(Logger::INFO, 'No registered NPC for a need change of ' . (string) ($event->payload['actor_name'] ?? ''));

            return;
        }

        $data = $context->npcData($characterId);
        $state = is_array($data['state'] ?? null) ? $data['state'] : [];
        $changedAt = is_array($data['changed_at'] ?? null) ? $data['changed_at'] : [];
        if ((int) ($changedAt[$need] ?? 0) > $event->gamets) {
            return;
        }
        $cleared = ($event->payload['cleared'] ?? false) === true;
        $state[$need] = !$cleared;
        $state[$need . '_no_supplies'] = !$cleared && ($event->payload['no_supplies'] ?? false) === true;
        $changedAt[$need] = $event->gamets;

        if (!$context->setNpcData($characterId, ['state' => $state, 'changed_at' => $changedAt])) {
            $context->log(Logger::WARN, "Need state of NPC {$characterId} was not saved (stale read or another save).");
        }
    }

    /**
     * Returns the character id of the event's follower: the actor the game sent, or the one NPC of that name.
     */
    private function followerId(PluginContext $context, GameEventRecordedEvent $event): ?int {
        foreach ($event->charactersPresent as $character) {
            if (($character['role'] ?? null) === 'follower' && is_int($character['character_id'] ?? null)) {
                return $character['character_id'];
            }
        }
        $name = trim((string) ($event->payload['actor_name'] ?? ''));
        $npc = $name === '' ? null : $context->core()->npcs()->byName($name);

        return $npc === null ? null : (int) $npc['characterId'];
    }

    /**
     * Returns the chim_ineed section of the answering NPC's prompt: its needs, the instructions, and the line
     * for this turn (idle comment, or the talk mention chance). [] when the NPC needs nothing.
     *
     * @return list<string>
     */
    private function sectionLines(PluginContext $context, ContextSectionsPayload $turn): array {
        if ($turn->npcCharacterId === null) {
            return [];
        }
        $state = $context->npcData($turn->npcCharacterId)['state'] ?? [];
        $description = is_array($state) ? self::describe($state) : '';
        if ($description === '') {
            return [];
        }

        $lines = ["Needs: {$description}"];
        if ($context->setting('inject_prompt') === true) {
            array_push($lines, ...self::INSTRUCTIONS);
        }
        $kind = $turn->turnKind();
        if ($kind === TurnKind::BORED) {
            $lines[] = "This is a quiet/bored moment. You are currently {$description}. Make this idle line a short in-character comment about that need. Do not mention mods, meters, or game menus.";
        } elseif ($kind === TurnKind::PLAYER) {
            $chance = (int) $context->setting('talk_mention_chance');
            if ($chance > 0 && ($chance >= 100 || random_int(1, 100) <= $chance)) {
                $lines[] = "You are currently {$description}. In this reply, briefly bring that up in character (ask for food or water, or eat or drink if you have it). Keep it short. Do not mention mods, meters, or game menus.";
            }
        }

        return $lines;
    }

    /**
     * Answers the comment the game asks for (CHIM_API.RequestTurn) when a need starts or an idle moment comes.
     */
    private function answerTurn(TurnRequestedPayload $turn): TurnRequestedPayload {
        if ($turn->name() !== 'need_changed') {
            return $turn->skip('unknown_event');
        }
        $need = (string) ($turn->details['need'] ?? '');
        if (!in_array($need, self::NEEDS, true)) {
            return $turn->skip('unknown_need');
        }
        $noSupplies = ($turn->details['no_supplies'] ?? false) === true;
        $prefix = ($turn->details['bored'] ?? false) === true ? 'You have a quiet moment. ' : '';
        // The same prompts the CHIM (Legacy) bridge sent with requestMessageForActor.
        $prompt = match (true) {
            $need === 'thirsty' && $noSupplies => 'You are thirsty and have nothing to drink. Make one short in-character comment about needing water.',
            $need === 'thirsty' => 'You are thirsty. Make one short in-character comment about needing a drink.',
            $noSupplies => 'You are hungry and have no food. Make one short in-character comment about needing a meal.',
            default => 'You are hungry. Make one short in-character comment about needing food.',
        };
        $situation = $turn->speakerName . ' is ' . self::describe([$need => true, $need . '_no_supplies' => $noSupplies]) . '.';

        return $turn->speak(
            $prefix . $prompt . ' Do not mention mods, meters, or game menus.',
            ['situation' => $situation, 'max_words' => 25],
        );
    }

    /**
     * Describes a need state as the CHIM (Legacy) plugin did, such as "hungry and has no food; thirsty".
     *
     * @param array<string, mixed> $state
     */
    private static function describe(array $state): string {
        $parts = [];
        if (($state['hungry'] ?? false) === true) {
            $parts[] = ($state['hungry_no_supplies'] ?? false) === true ? 'hungry and has no food' : 'hungry';
        }
        if (($state['thirsty'] ?? false) === true) {
            $parts[] = ($state['thirsty_no_supplies'] ?? false) === true ? 'thirsty and has nothing to drink' : 'thirsty';
        }

        return implode('; ', $parts);
    }
}
