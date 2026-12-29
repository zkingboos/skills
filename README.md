# Skills

Coleção de Agent Skills para uso com Claude Code / Claude Agent SDK.

## Como instalar

1. Clone este repositório:
   ```bash
   git clone https://github.com/zkingboos/skills.git
   ```
2. Copie as skills que você quiser para a pasta de skills do seu agente (geralmente `~/.claude/skills/` ou `~/.agents/skills/`):
   ```bash
   cp -r skills/<nome-da-skill> ~/.claude/skills/
   ```
   Ou, para instalar todas de uma vez:
   ```bash
   cp -r skills/*/ ~/.claude/skills/
   ```
3. Reinicie/recarregue o Claude Code. As skills aparecerão disponíveis para uso (via `/nome-da-skill` ou acionadas automaticamente conforme a descrição de cada uma).

## Observação

Algumas destas skills são de autoria própria, outras foram instaladas de coleções públicas de terceiros (ex.: `mantis-*`, `massgen-*`, `superpowers`). Verifique o conteúdo de cada `SKILL.md` antes de usar.
