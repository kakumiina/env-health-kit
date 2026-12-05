#!/bin/bash
# env-health / lib.sh — check.sh と regress.sh が共有する部品（読み取り専用）
#
# 状態は5つだけ:
#   PASS    測れて、問題なし
#   WARN    測れて、注意水準
#   FAIL    測れて、異常
#   UNKNOWN 測れなかった（コマンドが無い・タイムアウト・解析失敗）。「取れない」は全部ここ
#   SKIPPED 自分で「対象外」と決めたもの（ignore.json に理由つきで登録したものなど）
#
# 「測れなかった」を PASS に倒さないのがいちばん大事な約束。

export HOMEBREW_NO_AUTO_UPDATE=1          # brew outdated が勝手に brew update を走らせないように
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
LC_ALL=C

# ---- 設定の読み込み -------------------------------------------------------
: "${ENV_HEALTH_CONFIG:=$HOME/.config/env-health/config.sh}"
if [ -f "$ENV_HEALTH_CONFIG" ]; then
  # shellcheck disable=SC1090
  . "$ENV_HEALTH_CONFIG"
fi
: "${EH_STATE_DIR:=$HOME/.local/state/env-health}"
: "${EH_IGNORE_FILE:=$HOME/.config/env-health/ignore.json}"

# ---- 出力 -----------------------------------------------------------------
EH_N_PASS=0; EH_N_WARN=0; EH_N_FAIL=0; EH_N_UNKNOWN=0; EH_N_SKIPPED=0
ok()      { printf "  PASS    %s\n" "$*"; EH_N_PASS=$((EH_N_PASS+1)); }
warn()    { printf "  WARN    %s\n" "$*"; EH_N_WARN=$((EH_N_WARN+1)); }
bad()     { printf "  FAIL    %s\n" "$*"; EH_N_FAIL=$((EH_N_FAIL+1)); }
unknown() { printf "  UNKNOWN %s\n" "$*"; EH_N_UNKNOWN=$((EH_N_UNKNOWN+1)); }
skipped() { printf "  SKIPPED %s\n" "$*"; EH_N_SKIPPED=$((EH_N_SKIPPED+1)); }
info()    { printf "  --      %s\n" "$*"; }
sec()     { printf "\n===== %s =====\n" "$*"; }

have() { command -v "$1" >/dev/null 2>&1; }

# ---- 検査の完遂チェック ---------------------------------------------------
# 各検査は最初に require <id> で「やる予定」を登録し、走り終えたら seen <id> を呼ぶ。
# 最後に finish_completeness が予定と実績を照合し、欠けていたら FAIL を出す。
# 途中で検査が黙って飛ばされたのに「全部PASS」に見える事故を防ぐため。
EH_REQUIRED=""
EH_SEEN=""
require() { EH_REQUIRED="$EH_REQUIRED $*"; }
seen()    { EH_SEEN="$EH_SEEN $1"; printf "::EHSEEN %s\n" "$1"; }
finish_completeness() {
  local missing="" total=0 id
  for id in $EH_REQUIRED; do
    total=$((total+1))
    case " $EH_SEEN " in *" $id "*) ;; *) missing="$missing $id" ;; esac
  done
  sec "検査完了チェック"
  if [ -n "$missing" ]; then
    bad "必須検査が未完了:${missing} — この回の総合を「正常」と書かない"
  else
    ok "必須検査 ${total}件 すべて完了"
  fi
}

# ---- タイムアウト付き実行 --------------------------------------------------
# macOS には timeout が無い。bash 3.2 の wait はパイプ内で固まることがあるので kill -0 で見張る。
# 使い方: tmo 秒 コマンド...   タイムアウト時は 124 を返す
tmo() {
  local s=$1; shift
  "$@" &
  local pid=$! i=0 max=$(( s * 10 ))
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.1
    i=$((i+1))
    if [ "$i" -ge "$max" ]; then
      kill -9 "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      return 124
    fi
  done
  wait "$pid" 2>/dev/null
}

# ---- ファイルの鮮度（時間） ------------------------------------------------
# 使い方: age_hours <path>  → 最終更新からの経過時間（整数・時間）。無ければ空
age_hours() {
  local f=$1 m now
  [ -e "$f" ] || return 1
  m=$(stat -f %m "$f" 2>/dev/null) || return 1
  now=${EH_NOW:-$(date +%s)}
  echo $(( (now - m) / 3600 ))
}

# ---- 前回比 ---------------------------------------------------------------
# 自分自身を内側で実行して出力を保存し、last_compare.py で前回と比べる。
# 呼び出し側: eh_wrap_with_compare <check|regress> "$@"
eh_wrap_with_compare() {
  local kind=$1; shift
  [ -n "${EH_INNER:-}" ] && return 0
  [ -n "${EH_NO_COMPARE:-}" ] && return 0
  local dir out rc
  dir="$(cd "$(dirname "${BASH_SOURCE[1]:-$0}")" && pwd)"
  [ -f "$dir/last_compare.py" ] || return 0
  mkdir -p "$EH_STATE_DIR" 2>/dev/null
  out="$EH_STATE_DIR/last-$kind.out"
  EH_INNER=1 bash "${BASH_SOURCE[1]:-$0}" "$@" >"$out" 2>&1
  rc=$?
  grep -v '^::EHSEEN ' "$out"
  python3 "$dir/last_compare.py" "$kind" "$out" "$EH_STATE_DIR/last.json"
  exit "$rc"
}
