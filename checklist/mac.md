# 検査項目リスト — Mac

エージェントへ: 各項目の「コマンド例」はヒント。環境に合わせて自分でコマンドを選んでよい。
ただし **読み取り専用のコマンドだけ** を使うこと（install・update・rm・kill・設定変更はしない）。
各項目に検査IDを付けて判定（PASS/WARN/FAIL/UNKNOWN/SKIPPED）を出す。採点は `scoring.md`。

参考実装: `reference/mac/scripts/check.sh`（下の項目をそのままシェルにしたもの）

## H1 マシン

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h1_disk | 起動ディスクの使用率 | 80%超 WARN／90%超 FAIL | `df -k /System/Volumes/Data`。**`df -h /` は使わない**（APFSスナップショットの分だけ空きが多く見える） |
| h1_snapshot | ローカルスナップショットの本数 | 情報のみ | `tmutil listlocalsnapshots /`。残っている間はファイルを消しても空きが増えない |
| h1_swap | swap 使用量 | 4GB超 WARN（目安は本人が決める） | `sysctl -n vm.swapusage` |
| h1_memory | メモリ空き率 | 15%以下 WARN | `memory_pressure` の `System-wide memory free percentage` |
| h1_big | ディスクが WARN 以上のときだけ、ホーム直下の大きいもの上位5 | 情報のみ | `du -sk ~/* ~/.[!.]*`（時間がかかるので上限60秒） |

## H2 セキュリティ

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h2_sip | システム整合性保護 | 無効なら WARN | `csrutil status` |
| h2_filevault | ディスク暗号化 | 無効なら WARN（理由があれば例外登録で SKIPPED） | `fdesetup isactive` |
| h2_os_update | OS の更新待ち | 重要更新が溜まっていれば WARN | `softwareupdate -l`（ネットに問い合わせる・少し時間がかかる） |
| h2_secret_perms | APIキー等を置いたファイルの権限 | 600 以外は FAIL | `stat -f %OLp <ファイル>`。対象ファイルは本人に聞く |
| h2_secret_tracked | 秘密っぽいファイルが git に追跡されていないか | 1件でも FAIL | `git ls-files` を `.env` `secret` `credential` `.pem` `id_rsa` で絞る。エージェントの設定フォルダ（`~/.claude` など）が git 管理なら必ず見る |

## H3 CLI・更新

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h3_cli_present | 主要CLIがあるか（git, node, npm, python3, brew, claude, codex, gh など） | 無ければ WARN（本人が使うエージェントのCLIが無い・動かないときは scoring.md H3 の1本 -2） | `command -v <名前>` |
| h3_cli_run | 主要CLIが **実際に動くか** | `--version` が失敗・空・10秒超で FAIL | 「入っている」と「動く」は別物。更新直後に起動しなくなる事故がある |
| h3_npm_outdated | npm グローバルの更新可否 | 更新ありは WARN（**減点しない**） | `npm outdated -g --depth=0`。出力が空でも終了コードが0でなければ UNKNOWN |
| h3_brew_outdated | Homebrew の更新可否 | 同上 | `HOMEBREW_NO_AUTO_UPDATE=1 brew outdated --quiet`。環境変数を付けないと勝手に brew update が走る |

## H4 常駐・定期実行

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h4_launchd | 自分で入れた launchd ジョブ（`~/Library/LaunchAgents`） | last exit≠0 で FAIL／起動から60秒未満で FAIL（再起動ループ）／5分未満で WARN | `launchctl list`。**PID が `-` は異常ではない**（周期ジョブの待機中）。落ちても即起こし直されるサービスは last exit が0に見えるので、`ps -o etime= -p <PID>` で経過時間を見る。マシン起動10分以内は判定しない |
| h4_cron | crontab の行 | 情報のみ（消えたら困る行は H6 へ） | `crontab -l` |
| h4_pm2 | pm2 を使っていればプロセスの状態 | online 以外 WARN／異常再起動3回以上 WARN | `pm2 jlist`。**online は健康の証拠ではない**（中のブラウザが死んでも online のまま） |
| h4_ports | 待ち受けポート | 正体が登録されていないものを WARN | `lsof -nP -iTCP -sTCP:LISTEN`。正体が分かったものは例外リストに登録して以後鳴らさない。49152以上はアプリが毎回変える番号なので判定外 |

## H5 外部接続

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h5_mcp | MCP サーバーの接続 | 失敗 1本 FAIL | `claude mcp list`（Codex なら `codex mcp list`） |
| h5_http | 自分で動かしているローカルサービスの生存 | 応答なし FAIL | 対象URLは本人に聞く。`curl -s -o /dev/null -w '%{http_code}' <URL>` |
| h5_net | ネットにつながるか | つながらなければ FAIL | 本人が普段使うAPIのドメインに軽く問い合わせる |

## H6 回帰（自分の環境の台帳）

一度起きた事故を1件ずつ足していく。最初は空でいい。例:

- バックアップや自動の仕事が **実際に** 出力を書いているか。出力ファイルの更新時刻で確かめる（成功ログだけ出て中身が空、という止まり方がある）
- アップデートで消えがちな設定の1行が残っているか
- 消えると困る cron の行がコメントアウトされていないか

参考実装: `reference/mac/scripts/regress.sh` と `reference/mac/examples/regress.d/`

## 最後に

- 予定した検査IDの一覧と、実際に判定を出したIDを照合する。欠けがあれば「検査が完了していない」と報告する
- 報告は `report-template.md` の形で
