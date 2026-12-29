#!/usr/bin/env bash
# backlog.sh — visão das issues pendentes por repositório (BarberGrid).
#
# Classifica cada issue aberta em:
#   PENDENTE        — sem PR, sem worker/item, sem bloqueio de label
#   EM PROGRESSO    — há worker ou item Orca ativo ligada ao número
#   TEM PR ABERTO   — existe PR aberto referenciando a issue
#   ENTREGUE        — existe PR mergeado referenciando (aguarda staging/fechamento)
#   NEEDS FRONTEND  — label "needs frontend" (frontend é somente leitura)
#
# Uso:
#   backlog.sh                 # resumo + lista de pendentes (mais antigas primeiro)
#   backlog.sh --limit 50      # muda o tamanho da lista de pendentes (default 30)
#   backlog.sh --json          # saída JSON (um objeto por issue)
#   backlog.sh --all           # lista todas as categorias, não só pendentes
#   backlog.sh --repo "owner/repo"  # restringe repositórios
#
# Variáveis: BACKLOG_REPOS (default: "BarberGrid/BarberGrid-Backend BarberGrid/voxty-accounts")
set -uo pipefail

REPOS="${BACKLOG_REPOS:-BarberGrid/BarberGrid-Backend BarberGrid/voxty-accounts}"
LIMIT=30
MODE=text
SHOW_ALL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --json) MODE=json; shift ;;
    --all) SHOW_ALL=1; shift ;;
    --limit) LIMIT="$2"; shift 2 ;;
    --repo) REPOS="$2"; shift 2 ;;
    *) echo "argumento desconhecido: $1" >&2; exit 2 ;;
  esac
done

command -v gh >/dev/null 2>&1 || { echo "ERRO: gh não encontrado" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERRO: jq não encontrado" >&2; exit 1; }

# Workers e items Orca ativos (melhor esforço; se falhar, segue sem essa coluna).
# Só títulos de trabalho ativo: workers não-finalizados e items in_progress/planned.
ACTIVE_NUMBERS="$(
  { "${ORCA_CLI_COMMAND:-orca}" bot work list --json 2>/dev/null \
      | jq -r '.result.items[]? | select((.state // "") | test("finished|failed|cancelled|skipped"; "i") | not) | .title // empty'
    "${ORCA_CLI_COMMAND:-orca}" bot item list --all --json 2>/dev/null \
      | jq -r '.result.items[]? | select(.status == "in_progress" or .status == "planned") | .title // empty'; } \
  | grep -oE '#[0-9]+' | tr -d '#' | sort -u | tr '\n' ' '
)"

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
: > "$TMP"

for repo in $REPOS; do
  short="${repo#*/}"

  # Mapa issue -> PRs (abertos e mergeados), via #n em título/corpo/branch.
  pr_map="$(
    { gh pr list --repo "$repo" --state open --limit 200 \
        --json number,title,body,headRefName --jq '.[] + {state:"OPEN"}' 2>/dev/null
      gh pr list --repo "$repo" --state merged --limit 300 \
        --json number,title,body,headRefName,mergedAt --jq '.[] + {state:"MERGED"}' 2>/dev/null
    } | jq -s '
      [ .[] | . as $pr
        | ([ ($pr.title + " " + ($pr.body // "") + " " + ($pr.headRefName // ""))
             | scan("#[0-9]+") | ltrimstr("#") | tonumber ] | unique)
        | .[] as $n | {n: $n, pr: $pr.number, state: $pr.state} ]
      | group_by(.n) | map({key: (.[0].n|tostring),
          value: {open: ([.[] | select(.state=="OPEN") | .pr]),
                  merged: ([.[] | select(.state=="MERGED") | .pr])}})
      | from_entries
    ' 2>/dev/null)"

  [[ -z "$pr_map" ]] && pr_map='{}'

  gh issue list --repo "$repo" --state open --limit 300 \
    --json number,title,labels,createdAt,updatedAt,comments 2>/dev/null \
    | jq --arg repo "$repo" --arg short "$short" --argjson map "$pr_map" --arg active "$ACTIVE_NUMBERS" '
      ($active | split(" ") | map(select(. != ""))) as $activeNums
      | .[] | . as $i
      | ($map[$i.number|tostring]) as $m
      | (if ($i.labels | map(.name) | index("needs frontend")) then "NEEDS_FRONTEND"
         elif (($m.open // []) | length) > 0 then "TEM_PR_ABERTO"
         elif (($m.merged // []) | length) > 0 then "ENTREGUE"
         elif (($i.number|tostring) as $n | $activeNums | index($n)) then "EM_PROGRESSO"
         else "PENDENTE" end) as $cat
      | { repo: $repo, short: $short, number: $i.number, title: $i.title,
          labels: ($i.labels | map(.name)), createdAt: $i.createdAt, updatedAt: $i.updatedAt,
          comments: ($i.comments | length), category: $cat,
          openPRs: ($m.open // []), mergedPRs: ($m.merged // []) }
    ' >> "$TMP"
done

if [[ "$MODE" == "json" ]]; then
  jq -s 'sort_by(.createdAt)' "$TMP"
  exit 0
fi

NOW="$(date -u +%Y-%m-%dT%H:%MZ)"
echo "== Backlog de issues — $NOW =="
jq -s -r '
  group_by(.short)[] |
  "── \(.[0].short) (\(length) abertas) ──",
  ( group_by(.category)[] |
    "  \(.[0].category): \(length)",
    ( if .[0].category == "PENDENTE" then
        sort_by(.createdAt) | .[] |
        "    #\(.number) [\(.createdAt[:10])] \(.title)"
      elif .[0].category == "EM_PROGRESSO" then
        .[] | "    #\(.number) \(.title) \(if (.openPRs|length)>0 then "(PR \(.openPRs[0]))" else "" end)"
      elif .[0].category == "TEM_PR_ABERTO" then
        .[] | "    #\(.number) \(.title) (PR \(.openPRs[0]))"
      elif .[0].category == "ENTREGUE" then
        .[] | "    #\(.number) \(.title) (PR mergeado \(.mergedPRs[0]))"
      else .[] | "    #\(.number) \(.title) [\(.comments) comentário(s)]"
      end )
  )
' "$TMP"

echo
echo "── PENDENTES (mais antigas primeiro, até $LIMIT) ──"
jq -s -r --argjson limit "$LIMIT" '
  [ .[] | select(.category == "PENDENTE") ] | sort_by(.createdAt) | .[0:$limit][] |
  "  \(.short)#\(.number) [\(.createdAt[:10])] \(.title)\(if (.comments>0) then " (\(.comments) com.)" else "" end)"
' "$TMP"

PENDING_TOTAL="$(jq -s '[ .[] | select(.category == "PENDENTE") ] | length' "$TMP")"
if [[ "$SHOW_ALL" == "0" && "$PENDING_TOTAL" -gt "$LIMIT" ]]; then
  echo "  ... e mais $((PENDING_TOTAL - LIMIT)) pendentes (--limit N ou --json)"
fi