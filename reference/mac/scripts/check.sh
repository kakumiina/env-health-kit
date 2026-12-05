#!/bin/bash
# env-health / check.sh — Mac で AI エージェントを動かす環境の健康診断（読み取り専用）
# 何も変更しない。install / update / restart / rm は一切しない。
#
# 使い方:  bash scripts/check.sh
# 設定:    ~/.config/env-health/config.sh（無くても動く。例は config.example.sh）

EH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$EH_DIR/lib.sh"
eh_wrap_with_compare check "$@"

# ---- 既定値（config.sh で上書きできる） ------------------------------------
: "${EH_CLIS:=git python3 node npm brew claude codex gh jq}"     # 入っているか見るCLI
: "${EH_CLI_RUN:=claude codex node npm gh}"                      # --version で実際に動くか見るCLI
: "${EH_SECRET_FILES:=}"            # パーミッション600であるべき秘密ファイル（空白区切り）
: "${EH_GIT_REPOS:=$HOME/.claude}"  # 秘密っぽいファイルが git 追跡されていないか見るリポジトリ
: "${EH_LAUNCHD_PATTERN:=}"         # 見張る launchd ラベルの正規表現。空なら ~/Library/LaunchAgents の自作分
: "${EH_HTTP_CHECKS:=}"             # "名前|URL" を空白区切り。ローカルサービスの生存確認
: "${EH_CHECK_PORTS:=1}"            # 1 なら正体不明のリッスンポートを WARN にする
: "${EH_CHECK_MCP:=1}"              # 1 なら claude mcp list で MCP の接続を見る
: "${EH_DISK_WARN:=80}"; : "${EH_DISK_FAIL:=90}"
: "${EH_SWAP_WARN_MB:=4096}"

require h1_disk h1_swap h1_memory h2_sip h2_filevault h2_secret_perms h2_secret_tracked \
        h3_cli_present h3_cli_run h3_npm_outdated h3_brew_outdated \
        h4_launchd h4_pm2 h4_ports h5_http h5_mcp

ignore_list() {  # ignore.json の配列から1列を取り出す: ignore_list <key> <field>
  python3 -c 'import json,sys
try: d=json.load(open(sys.argv[1]))
except Exception: sys.exit(0)
for x in d.get(sys.argv[2],[]): print(x.get(sys.argv[3],""))' "$EH_IGNORE_FILE" "$1" "$2" 2>/dev/null
}

echo "env-health check  $(date '+%Y-%m-%d %H:%M:%S')  macOS $(sw_vers -productVersion 2>/dev/null)"

# ============================================================== H1 マシン
sec "H1 マシン（ディスク・メモリ）"
# df -h / は APFS スナップショットの分だけ空きを多く見せる。実データは /System/Volumes/Data で見る
PCT=$(df -k /System/Volumes/Data 2>/dev/null | awk 'NR==2{gsub("%","",$5); print $5}')
AVAIL=$(df -h /System/Volumes/Data 2>/dev/null | awk 'NR==2{print $4}')
if [ -n "$PCT" ]; then
  if   [ "$PCT" -ge "$EH_DISK_FAIL" ]; then bad  "ディスク使用率 ${PCT}%（空き ${AVAIL}）"
  elif [ "$PCT" -ge "$EH_DISK_WARN" ]; then warn "ディスク使用率 ${PCT}%（空き ${AVAIL}）"
  else ok "ディスク使用率 ${PCT}%（空き ${AVAIL}）"; fi
else unknown "ディスク使用率が取れない（df /System/Volumes/Data 失敗）"; fi
SNAP=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')
info "ローカルスナップショット ${SNAP:-0}本（残っている間はファイルを消しても空きが増えない）"
if [ -n "$PCT" ] && [ "$PCT" -ge "$EH_DISK_WARN" ]; then
  info "ホーム直下の大きいもの上位5:"
  (cd "$HOME" && perl -e 'alarm 60; exec @ARGV' sh -c 'du -sk ./* ./.[!.]* 2>/dev/null | sort -rn | head -5') \
    | awk '{k=$1; $1=""; printf "            %6.1fGB %s\n", k/1048576, $0}'
fi
seen h1_disk

SW=$(sysctl -n vm.swapusage 2>/dev/null)
SWU=$(echo "$SW" | sed -n 's/.*used = \([0-9.]*\)M.*/\1/p')
if [ -n "$SWU" ]; then
  SWI=${SWU%.*}
  if [ "$SWI" -ge "$EH_SWAP_WARN_MB" ]; then warn "swap ${SWI}MB 使用（目安 ${EH_SWAP_WARN_MB}MB）— 居座っているアプリ・ブラウザを疑う"
  else ok "swap ${SWI}MB 使用"; fi
else unknown "swap が取れない（sysctl vm.swapusage 失敗）"; fi
seen h1_swap

MP=$(memory_pressure 2>/dev/null | sed -n 's/.*System-wide memory free percentage: *\([0-9]*\)%.*/\1/p')
if [ -n "$MP" ]; then
  [ "$MP" -le 15 ] && warn "メモリ空き ${MP}%" || ok "メモリ空き ${MP}%"
else unknown "メモリ空き率が取れない（memory_pressure 失敗）"; fi
info "uptime: $(uptime | sed 's/^ *//')"
seen h1_memory

# ============================================================== H2 セキュリティ
sec "H2 OS・セキュリティ"
if csrutil status 2>/dev/null | grep -q enabled; then ok "SIP 有効"; else warn "SIP 無効（または取得不可）"; fi
seen h2_sip

FV_REASON=$(python3 -c 'import json,sys
try: f=json.load(open(sys.argv[1])).get("filevault") or {}
except Exception: f={}
print(f.get("reason","") if f.get("ignore") else "")' "$EH_IGNORE_FILE" 2>/dev/null)
if fdesetup isactive >/dev/null 2>&1; then ok "FileVault 有効"
elif [ -n "$FV_REASON" ]; then skipped "FileVault 無効（ignore.json: ${FV_REASON}）"
else warn "FileVault 無効"; fi
seen h2_filevault

if [ -z "$EH_SECRET_FILES" ]; then
  skipped "秘密ファイルのパーミッション（EH_SECRET_FILES 未設定）"
else
  for F in $EH_SECRET_FILES; do
    F=$(eval echo "$F")
    if [ -f "$F" ]; then
      P=$(stat -f "%OLp" "$F")
      [ "$P" = "600" ] && ok "$F パーミッション 600" || bad "$F パーミッション ${P} — 600 にする"
    else warn "$F が無い（設定に書いたのに見つからない）"; fi
  done
fi
seen h2_secret_perms

for R in $EH_GIT_REPOS; do
  R=$(eval echo "$R")
  [ -d "$R/.git" ] || { info "$R は git リポジトリではない（対象外）"; continue; }
  GF=$(cd "$R" && git ls-files 2>/dev/null); GRC=$?
  if [ "$GRC" -ne 0 ]; then unknown "$R git ls-files 失敗(rc=$GRC)"; continue; fi
  N=$(printf '%s\n' "$GF" | grep -icE '(^|/)(\.env(\..*)?|secrets?|credentials?(\.json)?|.*\.pem|id_rsa|id_ed25519)$')
  [ "${N:-0}" -gt 0 ] && bad "$R に秘密っぽい追跡ファイル ${N}件（git ls-files で確認）" || ok "$R 秘密っぽいファイルの追跡なし"
done
seen h2_secret_tracked

# ============================================================== H3 CLI・更新
sec "H3 CLI・更新"
for C in $EH_CLIS; do
  if have "$C"; then info "$(printf '%-8s %s' "$C" "$(command -v "$C")")"
  else warn "$C が見つからない"; fi
done
seen h3_cli_present

# 「入っている」と「動く」は別物。更新直後に起動しなくなった CLI を拾うため実際に --version を叩く
for C in $EH_CLI_RUN; do
  have "$C" || continue
  OUT=$(tmo 10 "$C" --version 2>&1 </dev/null); RC=$?
  if   [ "$RC" -eq 124 ]; then bad "$C --version がタイムアウト(10秒)"
  elif [ "$RC" -ne 0 ];   then bad "$C --version が失敗 exit=$RC"
  elif [ -z "$OUT" ];     then bad "$C --version の出力が空"
  else ok "$C 動作 $(printf '%s' "$OUT" | head -1 | cut -c1-50)"; fi
done
seen h3_cli_run

# 更新は「見つける」だけ。当てるかは人が決める
if have npm; then
  NPM_OUT=$(tmo 30 npm outdated -g --depth=0 2>/dev/null); RC=$?
  if   [ "$RC" -eq 124 ]; then unknown "npm outdated タイムアウト"
  elif [ -n "$NPM_OUT" ]; then printf '%s\n' "$NPM_OUT" | awk 'NR>1{printf "  WARN    npm 更新あり %-28s %s -> %s\n",$1,$2,$4}'
  elif [ "$RC" -eq 0 ];   then ok "npm グローバルは最新"
  else unknown "npm outdated 失敗(rc=$RC)"; fi
else skipped "npm が無い"; fi
seen h3_npm_outdated

if have brew; then
  BO=$(tmo 60 brew outdated --quiet 2>/dev/null); RC=$?
  if   [ "$RC" -eq 124 ]; then unknown "brew outdated タイムアウト"
  elif [ "$RC" -ne 0 ];   then unknown "brew outdated 失敗(rc=$RC)"
  elif [ -n "$BO" ]; then warn "brew 更新あり $(printf '%s\n' "$BO" | wc -l | tr -d ' ')件: $(printf '%s ' $BO | cut -c1-120)"
  else ok "brew は最新"; fi
else skipped "brew が無い"; fi
seen h3_brew_outdated

# ============================================================== H4 サービス
sec "H4 サービス・デーモン"
# launchd: last exit≠0 は異常。PID が '-' は周期ジョブの待機中でもなるので異常扱いしない。
# KeepAlive のサービスは落ちても即座に起こし直されるので last exit は 0 に見える。
# → 起動から60秒未満なら再起動ループを疑う（マシン起動10分以内は判定しない）
if [ -z "$EH_LAUNCHD_PATTERN" ]; then
  LABELS=$(ls "$HOME/Library/LaunchAgents" 2>/dev/null | grep '\.plist$' | sed 's/\.plist$//' \
           | grep -vE '^(com\.apple|com\.google|com\.microsoft|us\.zoom|com\.adobe)' | paste -sd'|' -)
  PATTERN="^(${LABELS})$"
else PATTERN="$EH_LAUNCHD_PATTERN"; fi
BOOT=$(sysctl -n kern.boottime 2>/dev/null | sed 's/.*sec = \([0-9]*\).*/\1/')
UPSEC=$(( $(date +%s) - ${BOOT:-0} ))
LAUNCHD_N=0
if [ "$PATTERN" = "^()$" ]; then
  skipped "launchd（見張る対象なし。~/Library/LaunchAgents に自作ジョブが無い）"
else
  while read -r P S L; do
    [ -z "$L" ] && continue
    LAUNCHD_N=$((LAUNCHD_N+1))
    if [ "$S" != "0" ]; then bad "launchd $L last exit=$S"; continue; fi
    if [ "$P" = "-" ]; then info "launchd $L 待機中"; continue; fi
    if [ "$UPSEC" -lt 600 ]; then info "launchd $L pid=$P（起動直後のため再起動判定なし）"; continue; fi
    PL="$HOME/Library/LaunchAgents/$L.plist"
    if [ -f "$PL" ] && plutil -p "$PL" 2>/dev/null | grep -qE '"Start(Calendar)?Interval"' \
       && ! plutil -p "$PL" 2>/dev/null | grep -q '"KeepAlive"'; then
      info "launchd $L pid=$P（周期ジョブの実行中）"; continue
    fi
    ET=$(ps -o etime= -p "$P" 2>/dev/null | tr -d ' ')
    SEC=$(printf '%s' "$ET" | awk -F'[-:]' '{ if (index($0,"-")>0) print $1*86400+$2*3600+$3*60+$4;
      else if (NF==3) print $1*3600+$2*60+$3; else if (NF==2) print $1*60+$2 }')
    if   [ -n "$SEC" ] && [ "$SEC" -lt 60 ];  then bad  "launchd $L 起動から${SEC}秒 — 再起動ループの疑い"
    elif [ -n "$SEC" ] && [ "$SEC" -lt 300 ]; then warn "launchd $L 起動から${SEC}秒 — 最近再起動した"
    else ok "launchd $L pid=$P"; fi
  done < <(launchctl list 2>/dev/null | awk 'NR>1' | grep -E "[[:space:]]${PATTERN#^}" )
  [ "$LAUNCHD_N" -eq 0 ] && info "launchd: 対象ラベルが launchctl list に1件も無い（読み込まれていない可能性）"
fi
seen h4_launchd

# pm2: online は健康の証拠ではない（中で使っているブラウザが死んでも online のまま）。停止と再起動回数を見る
if have pm2; then
  J=$(tmo 30 pm2 jlist 2>/dev/null)
  if [ -n "$J" ]; then
    printf '%s' "$J" | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: print("  UNKNOWN pm2 jlist の解析に失敗"); sys.exit(0)
if not d: print("  --      pm2 プロセスなし")
for p in d:
    e=p.get("pm2_env",{}); n=p.get("name"); st=e.get("status"); r=e.get("unstable_restarts",0); rs=e.get("restart_time",0)
    if st!="online": print("  WARN    pm2 %s status=%s" % (n,st))
    elif r>=3:       print("  WARN    pm2 %s 異常再起動 %d回" % (n,r))
    else:            print("  PASS    pm2 %s online (restart %d)" % (n,rs))'
  else unknown "pm2 jlist が空かタイムアウト"; fi
else skipped "pm2 を使っていない"; fi
seen h4_pm2

# リッスンポート: 一覧を眺めるだけだと毎回手で調べることになる。
# 正体が分かったものを ignore.json の ports に登録し、載っていないものだけ WARN にする
if [ "$EH_CHECK_PORTS" = "1" ]; then
  KNOWN=$(ignore_list ports port)
  LS=$(tmo 15 lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null)
  if [ -z "$LS" ]; then unknown "lsof でリッスンポートが取れない"
  else
    printf '%s\n' "$LS" | awk 'NR>1{n=split($9,a,":"); print a[n]" "$1}' | sort -un | while read -r PORT CMD; do
      if printf '%s\n' "$KNOWN" | grep -qx "$PORT"; then info "port $PORT ($CMD) 既知"
      elif [ "$PORT" -ge 49152 ] 2>/dev/null; then info "port $PORT ($CMD) 動的ポート（アプリが毎回変える番号・判定外）"
      else printf "  WARN    port %s (%s) 正体未登録 — 分かったら ignore.json の ports へ\n" "$PORT" "$CMD"; fi
    done
  fi
else skipped "ポート検査（EH_CHECK_PORTS=0）"; fi
seen h4_ports

# ============================================================== H5 外部接続
sec "H5 外部接続"
if [ -z "$EH_HTTP_CHECKS" ]; then
  skipped "ローカルサービスの生存確認（EH_HTTP_CHECKS 未設定）"
else
  for ENT in $EH_HTTP_CHECKS; do
    NAME=${ENT%%|*}; URL=${ENT#*|}
    R=$(tmo 10 python3 -c '
import sys,urllib.request
try:
    r=urllib.request.urlopen(sys.argv[1],timeout=8); print("OK %d" % r.status)
except Exception as e: print("NG %s" % type(e).__name__)' "$URL" 2>&1)
    case "$R" in OK*) ok "$NAME 応答あり (${R#OK })" ;; *) bad "$NAME 応答なし ($URL ${R#NG })" ;; esac
  done
fi
seen h5_http

if [ "$EH_CHECK_MCP" = "1" ] && have claude; then
  MCP=$(tmo 45 claude mcp list 2>&1); RC=$?
  if [ "$RC" -eq 124 ]; then unknown "claude mcp list タイムアウト"
  else
    N=0
    while IFS= read -r LINE; do
      case "$LINE" in *:*) ;; *) continue ;; esac
      N=$((N+1))
      LL=$(printf '%s' "$LINE" | tr '[:upper:]' '[:lower:]')
      case "$LL" in
        *failed*|*✗*|*error*)  bad  "mcp $(printf '%s' "$LINE" | cut -c1-90)" ;;
        *connected*|*✓*)       ok   "mcp $(printf '%s' "$LINE" | sed 's/ - .*//' | cut -c1-60) 接続" ;;
        *)                      info "mcp $(printf '%s' "$LINE" | cut -c1-90)" ;;
      esac
    done <<< "$MCP"
    [ "$N" -eq 0 ] && info "MCP サーバーの登録なし"
  fi
elif [ "$EH_CHECK_MCP" = "1" ]; then skipped "claude が無いので MCP は見ない"
else skipped "MCP 検査（EH_CHECK_MCP=0）"; fi
seen h5_mcp

finish_completeness
echo
echo "===== check.sh 完了 ====="
