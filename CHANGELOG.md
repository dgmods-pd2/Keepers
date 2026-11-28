# Changelog — Keepers [DG Fork]

## [239.14] - 2026-11-28
### Corrigido
- **Crash `attempt to index local 'focus_enemy' (a nil value)` em `coplogicattack.lua:200` (`lua/coplogicattack.lua`):** Em vez de zerar `data.attention_obj` dentro de `_update_cover`, agora retorna com segurança quando `attention_obj` é `nil` ou tem unidade morta, e em `CopLogicAttack.update` transiciona o bot/inimigo para `'idle'` antes da linha 200.

## [239.13] - 2026-11-28
### Corrigido
- **Access violation (`0x78`) em `CopLogicAttack._update_cover` (`lua/coplogicattack.lua:55`):** Limpa `data.attention_obj` se `attention_obj.unit` foi destruído (ex.: quando um cliente cai/desconecta da partida) antes de chamar a função original do jogo, evitando crash no Host.

## [239.12] - 2026-11-28
### Corrigido
- **Conflito fatal `interrupt_dis = -1` com Restoration Mod (`lua/groupaistatebase.lua`, `lua/menumanager.lua`):** Alterado para `interrupt_dis = 0` em `revive` e `prioritize_threat_for_player` (no Restoration Mod, `-1` fazia `CopLogicBase.is_obstructed` falhar o objetivo instantaneamente ao detectar qualquer inimigo).
- **Estado de Keeper após revive (`lua/copbrain.lua`, `lua/coplogicattack.lua`, `lua/menumanager.lua`):**
  - `CopBrain:set_objective` agora usa `make_restore_keeper_state_objective` e reseta `data.kpr_mode = 1`.
  - `CopLogicAttack._update_cover` checa `data.kpr_is_keeper`.
  - `get_revive_assistants` e `dismiss_revive_assistants` ignoram bots em `revive`/`act`/`mkp_route` ou já em `rescuers`, e usam `send_state`.
- **Proteções contra sequestro de rotas/objetivos (`lua/menumanager.lua`):** `cover_reloading_unit`, `prioritize_threat_for_player` e `help_bag_nearby_loot` agora preservam bots em `mkp_route`/`mkp_bag`/`act`/`free`, sincronizam `kpr_following_peer_id` em `set_state` e limitam `balance_coop_escort` ao estado *loud* em heist sem players caídos.

## [239.11] - 2026-11-28
### Corrigido
- **Eliminada race condition no revive (`lua/groupaistatebase.lua`, `lua/copbrain.lua`, `lua/menumanager.lua`):**
  - Removido o loop manual `ForceRevive` que competia com o motor nativo e fazia o bot blipar / piscar o ícone infinitamente.
  - Em `GroupAIStateBase:add_special_objective`, SOs de `revive` em jogadores humanos agora removem o limite de distância (`search_dis_sq = nil`), usam `interval = 0.25`, `base_chance = 1`, `interrupt_dis = -1`, `interrupt_health = 0` e `haste = 'run'`.
  - Em `CopBrain:is_available_for_assignment`, `revive` agora sempre tem prioridade máxima sobre `kpr_is_keeper` (bots em posição fixa/patrulha).
  - Em `CopBrain:set_objective`, removida a chamada recursiva `Keepers:set_state(..., false)` que sobrescrevia `revive` com `follow` (agora limpa `kpr_is_keeper` / `kpr_keep_position` diretamente).
  - `cover_reloading_unit` e `prioritize_threat_for_player` não interferem mais enquanto houver algum jogador caído precisando de revive.

## [239.10] - 2026-11-28
### Corrigido
- **Bots marcados em posição fixa agora largam a posição para reviver (`lua/groupaistatebase.lua`):**
  - Limpa `kpr_is_keeper`, `kpr_keep_position` e `kpr_anchor_position` antes de despachar o bot mais próximo para `revive` (salvando o estado anterior em `Keepers.rescuers` para restaurar após o resgate).
  - Loop defensivo de `1.0s` enquanto o jogador estiver caído (`needs_help`): se o bot perder o objetivo `revive` ou nenhum bot estiver indo, re-despacha automaticamente o bot livre mais próximo.

## [239.9] - 2026-11-28
### Corrigido
- **Access violation (`0x0000000000000000`) em `get_special_mode_values` (`lua/menumanager.lua:620`):** `mvector3.copy(u_base.kpr_keep_position)` recebia `nil` quando um bot livre (que estava apenas seguindo, sem `kpr_keep_position`) era recrutado como assistente de cobertura no revive. Adicionado guard `u_base.kpr_keep_position and mvector3.copy(...) or nil` e restauração correta do modo `follow` em `dismiss_revive_assistants`.

## [239.8] - 2026-11-27
### Corrigido
- **Crash ao tentar reviver cliente (`lua/groupaistatebase.lua:190`):** `HuskPlayerDamage` (jogadores clientes) não possui o método `:need_revive()`. Adicionada checagem segura (`p_dmg.need_revive and ...` + fallback via `patient:movement():need_revive()` e `current_state_name()`).

## [239.7] - 2026-11-27
### Adicionado
- **Bots ajudam a ensacar loot em quantidade (`help_bag_nearby_loot`):** Ao iniciar a interação com pilhas de dinheiro, ouro, joias, armas, cocaína, metanfetamina, artefatos, etc. (excluindo caixas de depósito, fechaduras e drills), até 2 bots livres próximos (até 8m do loot) vão ajudar a ensacar outras pilhas ao redor e depois voltam a seguir o jogador (funciona para Host e Cliente via `KPR_BagLoot`).
- **Cobertura ao interagir (`lua/playerstandard.lua`):** Interações longas em combate (`timer >= 1.0s`) acionam a cobertura automática de um bot próximo.
- **Resgate anti-Taser e anti-Cloaker (`prioritize_threat_for_player`):** Quando Host ou Cliente entra em estado `tased` ou `incapacitated`, o bot livre mais próximo corre imediatamente para engajar e eliminar a ameaça.
- **Auto-escolta balanceada no Co-op (`balance_coop_escort`):** Se um cliente se afastar >15m do Host sem nenhum bot por perto e o Host tiver 2+ bots livres seguindo, um bot passa automaticamente a escoltar o cliente.

## [239.6] - 2026-11-27
### Melhorado
- **Prioridade Máxima de Revive para Players (`lua/groupaistatebase.lua`):**
  - SOs de `revive` em jogadores humanos agora usam `interval = 0.25`, `haste = 'run'`, `interrupt_dis = -1` e `interrupt_health = 0` para que o bot corra imediatamente e não aborte o resgate por causa de inimigos próximos.
  - Se nenhum bot assumir o resgate em `0.35s` (ex.: todos em modo defender/patrulhar/carregando bolsa), o sistema força o bot livre mais próximo a interromper sua tarefa atual e ir levantar o jogador (restaurando o estado anterior ao terminar).
- **Assistentes de Cobertura no Revive (`lua/menumanager.lua`):** `get_revive_assistants` agora também recruta bots livres dentro de 20m para cobrir o jogador caído enquanto um bot o levanta.
- **Inteligência de Cobertura ao Recarregar (`lua/menumanager.lua`, `lua/playerstandard.lua`, `lua/copactionreload.lua`):** Quando um jogador (Host ou Cliente via `KPR_ReloadCover`) ou bot recarrega em combate, o bot livre mais próximo (sem rota/defesa fixa) se aproxima para dar cobertura por `2.5s` antes de retornar ao objetivo anterior.

## [239.5] - 2026-11-27
### Corrigido
- Atualizadas as `dependencies` em `mod.txt` (`GoonMod's Custom Waypoints [DG Fork]` e `No Duplicated Bullets [DG Fork]`) para apontar para os repositórios `dgmods-pd2` em vez das URLs mortas de `pd2mods.z77.fr`.

## [239.4] - 2026-11-27
### Adicionado
- **Base Atualizada:** Migrado da v157 antiga para o fork da comunidade (`met94/payday2-mod-Keepers` v239.3).
- **Tradução PT-BR (`loc/portuguese.txt`):** Tradução completa dos menus para Português (Brasil), definida como padrão em `lua/menumanager.lua`.
- **Rótulos Claros nos Menus:** Identificação explícita das teclas nos modos de comando (`Ao apertar [F]`, `Ao apertar [Z]`, `Ao apertar a Hotkey`).
- **Auto-Updater:** Configurado com sufixo `[DG Fork]` e suporte ao Download Manager do SuperBLT (`dgmods-pd2/Keepers`).

### Corrigido & Ajustado
- **Modo Patrulha (`kpr_mode == 4`):** Corrigido em `lua/teamailogicidle.lua` e `lua/coplogicidle.lua` utilizando âncora fixa `kpr_anchor_position`, raio de 6m e intervalo de 4s.
- **Retorno Automático (`kpr_mode == 2`) e Retenção com Vida Baixa (`kpr_mode == 3`):** Corrigido o retorno automático e a retenção abaixo de 50% de HP.
- **Padrões Iniciais:** `primary_mode` ajustado para `2` (*Parado Fixo*) e `secondary_mode` para `3`.
- **Proteção Anti-Crash:** Adicionada proteção `or {}` em iterações `pairs` em `lua/groupaistatebase.lua`.
