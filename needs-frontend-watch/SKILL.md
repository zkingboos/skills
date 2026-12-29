# needs-frontend watch

Script que verifica atualizações em **issues** e **pull requests** com a label
`needs frontend` nos repositórios monitorados (`BarberGrid/BarberGrid-Backend`,
`BarberGrid/voxty-accounts`), reportando apenas o que mudou desde a última
execução.

## Uso

```bash
# Comparação com o estado anterior (reporta mudanças e salva novo estado)
skills/needs-frontend-watch/check-updates.sh

# Dry-run: não altera o estado
skills/needs-frontend-watch/check-updates.sh --no-save

# Lista o snapshot completo (ignora o diff) e salva baseline
skills/needs-frontend-watch/check-updates.sh --full
```

## O que ele detecta

- **Issues** com `needs frontend`: novos comentários (contagem + último
  autor/data), mudança de estado, issues que entram/saem da lista (abertas,
  fechadas, label removida). Marca issues `SEM resposta ainda` (0 comentários)
  no snapshot completo.
- **PRs** com `needs frontend`: novos commits (head), mudança de review
  decision, novos comentários, contagem de checks falhando.

## Estado

- `state/needs-frontend-watch.json` (relativo à home do bot). Primeira execução
  cria a baseline.
- Se a coleta voltar vazia com 5+ issues no estado anterior, o script assume
  falha transitória do `gh`, avisa e **não** sobrescreve o estado (exit 1).

## Variáveis de ambiente

- `NEEDS_FRONTEND_REPOS` — lista de repositórios (default: os dois acima).
- `NEEDS_FRONTEND_LABEL` — default `needs frontend` (com espaço).
- `NEEDS_FRONTEND_STATE` — caminho do arquivo de estado.

## Contexto de triagem

- Issue `needs frontend` conta como respondida se algum comentário responde o
  problema; sempre ler os comentários antes de listar como pendente.
- Frontend (`BarberGrid/BarberGrid`) é somente leitura: nada de escrever em
  issues/PRs de front. Este script só lê.