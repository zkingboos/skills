#!/usr/bin/env bash
# needs-frontend watch — reporta atualizações em issues e PRs com a label "needs frontend".
#
# Uso:
#   check-updates.sh            # compara com o estado anterior e salva novo estado
#   check-updates.sh --no-save  # modo dry-run: não altera o estado
#   check-updates.sh --full     # ignora o diff e lista tudo do snapshot atual
#
# Estado: ../../state/needs-frontend-watch.json (relativo a este script).
# Variáveis de ambiente para sobrescrever:
#   NEEDS_FRONTEND_REPOS  (default: "BarberGrid/BarberGrid-Backend BarberGrid/voxty-accounts")
#   NEEDS_FRONTEND_LABEL  (default: "needs frontend")
#
# Sai com 0 sempre; a saída é para humanos (uma linha por mudança). Primeira
# execução cria a baseline e lista o estado atual completo.
set -uo pipefail

REPOS="${NEEDS_FRONTEND_REPOS:-BarberGrid/BarberGrid-Backend BarberGrid/voxty-accounts}"
LABEL="${NEEDS_FRONTEND_LABEL:-needs frontend}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${NEEDS_FRONTEND_STATE:-$HERE/../../state/needs-frontend-watch.json}"

NO_SAVE=0
FULL=0
for arg in "$@"; do
  case "$arg" in
    --no-save) NO_SAVE=1 ;;
    --full) FULL=1 ;;
    *) echo "argumento desconhecido: $arg" >&2; exit 2 ;;
  esac
done

command -v gh >/dev/null 2>&1 || { echo "ERRO: gh não encontrado" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERRO: jq não encontrado" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || echo "AVISO: gh pode não estar autenticado" >&2

TMP_NEW="$(mktemp)"
trap 'rm -f "$TMP_NEW"' EXIT
printf '%s' '{"issues":{},"prs":{}}' > "$TMP_NEW"

for repo in $REPOS; do
  # ---- Issues abertas com a label ----
  numbers="$(gh issue list --repo "$repo" --state open --label "$LABEL" --limit 300 --json number --jq '.[].number' 2>/dev/null)"
  for n in $numbers; do
    gh issue view "$n" --repo "$repo" --json number,title,state,updatedAt,comments 2>/dev/null \
      | jq --arg repo "$repo" '
        {key: ($repo + "#" + (.number|tostring)),
         value: {
           title: .title,
           state: .state,
           updatedAt: .updatedAt,
           commentCount: (.comments | length),
           lastCommentId: (if (.comments|length) > 0 then .comments[-1].databaseId else null end),
           lastCommentAuthor: (if (.comments|length) > 0 then .comments[-1].author.login else null end),
           lastCommentAt: (if (.comments|length) > 0 then .comments[-1].createdAt else null end)
         }}' >> "$TMP_NEW.item"
  done

  # ---- PRs abertos com a label ----
  gh pr list --repo "$repo" --state open --label "$LABEL" --limit 300 \
    --json number,title,updatedAt,headRefOid,reviewDecision,comments,statusCheckRollup 2>/dev/null \
    | jq --arg repo "$repo" '
      .[] | {key: ($repo + "#" + (.number|tostring)),
             value: {
               kind: "pr",
               title: .title,
               state: "OPEN",
               updatedAt: .updatedAt,
               headOid: .headRefOid,
               reviewDecision: .reviewDecision,
               commentCount: (.comments | length),
               lastCommentId: (if (.comments|length) > 0 then .comments[-1].databaseId else null end),
               failedChecks: ([.statusCheckRollup[]? | select((.conclusion // .state // "") | test("FAILURE|TIMED_OUT|CANCELLED"; "i"))] | length)
             }}' >> "$TMP_NEW.item"
done

# Consolida os itens em um único JSON {issues:{}, prs:{}}
if [[ -f "$TMP_NEW.item" ]]; then
  jq -s '
    reduce .[] as $i ({issues:{}, prs:{}};
      if $i.value.kind == "pr"
      then .prs[$i.key] = $i.value
      else .issues[$i.key] = $i.value
      end)
  ' "$TMP_NEW.item" > "$TMP_NEW"
fi
rm -f "$TMP_NEW.item"

NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

if [[ ! -f "$STATE_FILE" || "$FULL" == "1" ]]; then
  # Baseline (ou --full): lista tudo.
  echo "== needs frontend watch — $NOW (snapshot completo) =="
  jq -r '
    "ISSUES com label needs frontend:",
    (.issues | to_entries[] |
      "  \(.key): \(.value.title) [\(.value.commentCount) comentário(s)\(if .value.commentCount == 0 then " — SEM resposta ainda" else "; último: \(.value.lastCommentAuthor // "?") \(.value.lastCommentAt // "?")" end)]"),
    "PRS com label:",
    (.prs | to_entries[] |
      "  \(.key): \(.value.title) [revisão: \(.value.reviewDecision // "sem review"); comentários: \(.value.commentCount); checks falhando: \(.value.failedChecks); head: \(.value.headOid[0:7])]")
  ' "$TMP_NEW" 2>/dev/null || cat "$TMP_NEW"
  if [[ "$NO_SAVE" == "0" ]]; then
    mkdir -p "$(dirname "$STATE_FILE")"
    jq --arg now "$NOW" '. + {checkedAt: $now}' "$TMP_NEW" > "$STATE_FILE"
    echo "(baseline salva em $STATE_FILE)"
  fi
  exit 0
fi

# ---- Diff contra o estado anterior ----
OLD="$STATE_FILE"

# Proteção: se a coleta falhou (gh transitório) o snapshot novo ficaria vazio e
# o estado perderia entradas. Nesse caso, avisa e não salva.
NEW_ISSUES="$(jq '.issues | length' "$TMP_NEW" 2>/dev/null || echo 0)"
OLD_ISSUES="$(jq '.issues | length' "$OLD" 2>/dev/null || echo 0)"
if [[ "$NEW_ISSUES" == "0" && "$OLD_ISSUES" -ge 5 ]]; then
  echo "AVISO: snapshot novo sem issues mas o estado tinha $OLD_ISSUES — provável falha do gh; estado NÃO salvo." >&2
  exit 1
fi
CHANGES="$(jq -r --slurpfile old "$OLD" '
  def prev($k): $old[0].issues[$k] // $old[0].prs[$k] // null;
  (.issues + .prs) as $all
  | ($old[0].issues + $old[0].prs) as $oldall
  | [ $all | to_entries[] | .key as $k | .value as $v | (prev($k)) as $o
      | select($o == null)
      | "NOVO: \($k): \($v.title)" ]
  + [ $oldall | to_entries[] | .key as $k | .value as $o
      | select($all[$k] == null)
      | "SAIU DA LISTA (fechada ou label removida): \($k): \($o.title)" ]
  + [ $all | to_entries[] | .key as $k | .value as $v | (prev($k)) as $o
      | select($o != null)
      | (if ($o.commentCount // 0) != ($v.commentCount // 0) or ($o.lastCommentId // null) != ($v.lastCommentId // null)
         then "COMENTÁRIOS \($k): \($o.commentCount // 0) -> \($v.commentCount // 0)\(if $v.commentCount > 0 then " (último: \($v.lastCommentAuthor // "?") em \($v.lastCommentAt // "?"))" else "" end)" else empty end)
      , (if $o.state != null and $v.state != null and $o.state != $v.state
         then "ESTADO \($k): \($o.state) -> \($v.state)" else empty end)
      , (if $o.kind == "pr" and $v.kind == "pr" and ($o.headOid // "") != ($v.headOid // "")
         then "NOVO COMMIT \($k): \($o.headOid[0:7]) -> \($v.headOid[0:7])" else empty end)
      , (if $o.kind == "pr" and $v.kind == "pr" and ($o.reviewDecision // "") != ($v.reviewDecision // "")
         then "REVIEW \($k): \($o.reviewDecision // "-") -> \($v.reviewDecision // "-")" else empty end)
      , (if $o.kind == "pr" and $v.kind == "pr" and ($o.failedChecks // 0) != ($v.failedChecks // 0)
         then "CHECKS FALHANDO \($k): \($o.failedChecks // 0) -> \($v.failedChecks // 0)" else empty end) ]
  | if length == 0 then ["SEM MUDANÇAS desde \($old[0].checkedAt // "?")"] else . end
' "$TMP_NEW" 2>/dev/null)"

echo "== needs frontend watch — $NOW =="
echo "$CHANGES"

if [[ "$NO_SAVE" == "0" ]]; then
  mkdir -p "$(dirname "$STATE_FILE")"
  jq --arg now "$NOW" '. + {checkedAt: $now}' "$TMP_NEW" > "$STATE_FILE"
fi