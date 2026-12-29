# issue-backlog

Script para ver as issues pendentes dos repositórios BarberGrid, com
classificação por estado.

- Script: `skills/issue-backlog/backlog.sh`
- Uso:
  - `backlog.sh` — resumo por categoria + lista de pendentes (mais antigas
    primeiro, até 30).
  - `backlog.sh --limit 50` — mais pendentes na lista.
  - `backlog.sh --json` — um objeto JSON por issue (repo, number, title,
    labels, createdAt, comments, category, openPRs, mergedPRs).
  - `backlog.sh --all` — lista todas as categorias em detalhe.
  - `backlog.sh --repo "owner/repo"` — restringe repositórios.
- Variável: `BACKLOG_REPOS` (default: BarberGrid/BarberGrid-Backend e
  BarberGrid/voxty-accounts).

## Categorias

- `PENDENTE` — sem PR, sem worker/item Orca ativo, sem label de bloqueio.
- `EM_PROGRESSO` — há worker Orca não-finalizado ou item in_progress/planned
  referenciando o número.
- `TEM_PR_ABERTO` — PR aberto referencia a issue (#n em título/corpo/branch).
- `ENTREGUE` — PR mergeado referencia (aguarda staging/fechamento).
- `NEEDS_FRONTEND` — label `needs frontend` (frontend é somente leitura).

O mapeamento de issue→PR é feita por `#<n>` em título, corpo e branch dos PRs
abertos e mergeados (últimos 300 mergeados). Workers/items Orca vêm de
`bot work list --json` e `bot item list --all --json` (só trabalho ativo).