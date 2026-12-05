#!/bin/bash
# env-health / regress.sh — 「一度直した罠が戻っていないか」だけを見る（読み取り専用）
#
# 新しい異常を探すのは check.sh。こちらは自分の環境で過去に起きた事故を1件ずつ登録していく台帳。
# 検査は ~/.config/env-health/regress.d/*.sh に1ファイル1件で置く（例は examples/regress.d/）。
#
# 1件の書き方（regress.d/10-backup-fresh.sh など）:
#   require backup-fresh                 # ← 予定に登録（最初に必ず）
#   fresh_within backup-fresh "$HOME/Backups/latest.log" 36 "夜間バックアップ"
#
# 使える部品:
#   fresh_within <id> <path> <時間> <説明>     ファイル/フォルダが指定時間以内に更新されているか
#   file_contains <id> <path> <正規表現> <説明> ファイルに必要な1行が残っているか（設定が消えていないか）
#   cmd_exists <id> <コマンド> <説明>           コマンドが入っているか
#   cron_has <id> <正規表現> <説明>             crontab に必要な行があるか
#   regress_pass / regress_fail / regress_warn / regress_unknown / regress_skip <id> <説明>
#                                              自分で判定したいとき

EH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$EH_DIR/lib.sh"
eh_wrap_with_compare regress "$@"

: "${EH_REGRESS_DIR:=$HOME/.config/env-health/regress.d}"

regress_pass()    { ok      "$(printf '%-28s %s' "$1" "$2")"; seen "$1"; }
regress_fail()    { bad     "$(printf '%-28s %s' "$1" "$2")"; seen "$1"; }
regress_warn()    { warn    "$(printf '%-28s %s' "$1" "$2")"; seen "$1"; }
regress_unknown() { unknown "$(printf '%-28s %s' "$1" "$2")"; seen "$1"; }
regress_skip()    { skipped "$(printf '%-28s %s' "$1" "$2")"; seen "$1"; }

# 「最後に成功した証拠」で見る。ジョブが起動したかではなく、出力先が実際に書かれたか。
# 成功風のログだけ出て中身が無い、という止まり方をここで拾う
fresh_within() {
  local id=$1 path=$2 hours=$3 label=$4 age
  path=$(eval echo "$path")
  if [ ! -e "$path" ]; then regress_fail "$id" "$label: $path が無い"; return; fi
  age=$(age_hours "$path") || { regress_unknown "$id" "$label: 更新時刻が取れない"; return; }
  if [ "$age" -le "$hours" ]; then regress_pass "$id" "$label: ${age}時間前に更新（上限${hours}時間）"
  else regress_fail "$id" "$label: ${age}時間更新なし（上限${hours}時間）— 止まっている"; fi
}

file_contains() {
  local id=$1 path=$2 re=$3 label=$4
  path=$(eval echo "$path")
  if [ ! -f "$path" ]; then regress_unknown "$id" "$label: $path が無い"; return; fi
  if grep -qE "$re" "$path" 2>/dev/null; then regress_pass "$id" "$label: 残っている"
  else regress_fail "$id" "$label: $path から消えた（パターン: $re）"; fi
}

cmd_exists() {
  local id=$1 c=$2 label=$3
  if have "$c"; then regress_pass "$id" "$label: $(command -v "$c")"
  else regress_fail "$id" "$label: $c が見つからない"; fi
}

cron_has() {
  local id=$1 re=$2 label=$3 ct
  ct=$(crontab -l 2>/dev/null) || { regress_unknown "$id" "$label: crontab が読めない"; return; }
  if printf '%s\n' "$ct" | grep -v '^[[:space:]]*#' | grep -qE "$re"; then regress_pass "$id" "$label: 登録あり"
  else regress_fail "$id" "$label: crontab に無い（またはコメントアウト）"; fi
}

echo "env-health regress.sh  $(date '+%Y-%m-%d %H:%M:%S')"
echo "一度直した罠が戻っていないかだけを見る。新しい異常は check.sh 側。"

sec "回帰チェック"
N_FILES=0
if [ -d "$EH_REGRESS_DIR" ]; then
  for f in "$EH_REGRESS_DIR"/*.sh; do
    [ -f "$f" ] || continue
    N_FILES=$((N_FILES+1))
    # shellcheck disable=SC1090
    . "$f"
  done
fi
[ "$N_FILES" -eq 0 ] && info "登録された回帰チェックなし（$EH_REGRESS_DIR に置く。例は examples/regress.d/）"

SUMMARY="正常 ${EH_N_PASS} / 注意 ${EH_N_WARN} / 再発 ${EH_N_FAIL} / 判定不能 ${EH_N_UNKNOWN}"
finish_completeness
echo
echo "===== 回帰チェック: ${SUMMARY} ====="
