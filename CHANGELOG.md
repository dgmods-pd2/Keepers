# Changelog — Keepers [DG Fork]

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
