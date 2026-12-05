# env-health 設定例 — ~/.config/env-health/config.sh にコピーして書き換える
# 書かなかった項目は既定値で動く。

# 入っているか見るCLI / --version で実際に動くか見るCLI
EH_CLIS="git python3 node npm brew claude codex gh jq"
EH_CLI_RUN="claude codex node npm gh"

# パーミッションが600であるべき秘密ファイル（APIキーを置いているファイルなど）
EH_SECRET_FILES="$HOME/.env"

# 秘密っぽいファイルが git に追跡されていないか見るリポジトリ
EH_GIT_REPOS="$HOME/.claude"

# 見張る launchd ラベル（正規表現）。空なら ~/Library/LaunchAgents にある自作ジョブ全部
EH_LAUNCHD_PATTERN=""

# ローカルサービスの生存確認。"名前|URL" を空白区切りで
EH_HTTP_CHECKS=""   # 例: "dashboard|http://127.0.0.1:3000/health"

# しきい値
EH_DISK_WARN=80
EH_DISK_FAIL=90
EH_SWAP_WARN_MB=4096
