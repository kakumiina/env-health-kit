# 検査項目リスト — Windows

エージェントへ: 各項目の「コマンド例」は PowerShell でのヒント。環境に合わせて自分でコマンドを選んでよい。
ただし **読み取り専用のコマンドだけ** を使うこと（インストール・更新・削除・停止・設定変更はしない）。
管理者権限が要るコマンドは、権限が無ければ UNKNOWN（理由: 管理者権限なし）とし、勝手に昇格しない。
各項目に検査IDを付けて判定（PASS/WARN/FAIL/UNKNOWN/SKIPPED）を出す。採点は `scoring.md`。

> このリストは Mac 版と同じ考え方で作った検査項目です。スクリプトの参考実装は Mac 版だけです。

## H1 マシン

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h1_disk | システムドライブの使用率 | 80%超 WARN／90%超 FAIL | `Get-PSDrive C` の Used / Free から計算 |
| h1_pagefile | ページファイルの使用量 | 目安超え WARN（目安は本人が決める） | `Get-CimInstance Win32_PageFileUsage`（CurrentUsage / AllocatedBaseSize） |
| h1_memory | メモリ空き率 | 15%以下 WARN | `Get-CimInstance Win32_OperatingSystem` の FreePhysicalMemory / TotalVisibleMemorySize |
| h1_big | ディスクが WARN 以上のときだけ、ユーザーフォルダ直下の大きいもの上位5 | 情報のみ | `Get-ChildItem $env:USERPROFILE -Directory` ごとに合計サイズ（時間がかかるので上限を決める） |
| h1_wsl | WSL を使っていれば仮想ディスクの大きさ | 情報のみ | `wsl -l -v`。仮想ディスク（ext4.vhdx）は中で消しても自動では縮まない |

## H2 セキュリティ

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h2_defender | ウイルス対策が動いているか | 無効 FAIL／定義が7日以上古い WARN | `Get-MpComputerStatus`（RealTimeProtectionEnabled・AntivirusSignatureLastUpdated）。他社製品を使っていれば SKIPPED と理由 |
| h2_firewall | ファイアウォール | 有効でないプロファイルがあれば WARN | `Get-NetFirewallProfile`（Enabled） |
| h2_bitlocker | ディスク暗号化 | 無効 WARN（理由があれば例外登録） | `Get-BitLockerVolume`（管理者権限）。Home版はデバイスの暗号化の有無で見る |
| h2_os_update | Windows Update | 最後の更新が30日以上前なら WARN | `Get-HotFix \| Sort-Object InstalledOn -Descending \| Select -First 1` |
| h2_secret_perms | APIキー等を置いたファイルの権限 | 本人以外（Everyone・Users）が読めれば FAIL | `icacls <ファイル>`。対象ファイルは本人に聞く |
| h2_secret_tracked | 秘密っぽいファイルが git に追跡されていないか | 1件でも FAIL | `git ls-files` を `.env` `secret` `credential` `.pem` `id_rsa` で絞る。エージェントの設定フォルダ（`%USERPROFILE%\.claude` など）が git 管理なら必ず見る |

## H3 CLI・更新

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h3_cli_present | 主要CLIがあるか（git, node, npm, python, winget, claude, codex, gh など） | 無ければ WARN（本人が使うエージェントのCLIが無い・動かないときは scoring.md H3 の1本 -2） | `Get-Command <名前>` |
| h3_cli_run | 主要CLIが **実際に動くか** | `--version` が失敗・空・10秒超で FAIL | 「入っている」と「動く」は別物 |
| h3_npm_outdated | npm グローバルの更新可否 | 更新ありは WARN（**減点しない**） | `npm outdated -g --depth=0` |
| h3_winget_outdated | winget の更新可否 | 同上 | `winget upgrade`（一覧を出すだけ。`--all` は付けない） |

## H4 常駐・定期実行

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h4_tasks | 自分で作ったタスクスケジューラの仕事 | 前回結果≠0 で FAIL／次回実行が無い（止まっている）で WARN | `Get-ScheduledTask \| Where-Object TaskPath -notlike '\Microsoft\*' \| Get-ScheduledTaskInfo`（LastTaskResult・LastRunTime・NextRunTime）。0 以外でも 267009（実行中）は異常ではない |
| h4_services | 自分で入れたサービス | 自動起動なのに停止していれば WARN | `Get-Service \| Where-Object StartType -eq Automatic` のうち本人が入れたもの |
| h4_pm2 | pm2 を使っていればプロセスの状態 | online 以外 WARN／異常再起動3回以上 WARN | `pm2 jlist`。online は健康の証拠ではない |
| h4_ports | 待ち受けポート | 正体が登録されていないものを WARN | `Get-NetTCPConnection -State Listen` と `Get-Process -Id <OwningProcess>`。正体が分かったものは例外リストへ。49152以上は判定外 |

## H5 外部接続

| ID | 見るもの | 判定 | コマンド例・注意 |
|---|---|---|---|
| h5_mcp | MCP サーバーの接続 | 失敗 1本 FAIL | `claude mcp list`（Codex なら `codex mcp list`） |
| h5_http | 自分で動かしているローカルサービスの生存 | 応答なし FAIL | 対象URLは本人に聞く。`Invoke-WebRequest <URL> -UseBasicParsing -TimeoutSec 8` |
| h5_net | ネットにつながるか | つながらなければ FAIL | `Test-NetConnection <普段使うAPIのドメイン> -Port 443` |

## H6 回帰（自分の環境の台帳）

一度起きた事故を1件ずつ足していく。最初は空でいい。例:

- 自動の仕事が **実際に** 出力を書いているか。出力ファイルの更新時刻 `(Get-Item <path>).LastWriteTime` で確かめる（成功ログだけ出て中身が空、という止まり方がある）
- アップデートで消えがちな設定の1行が残っているか（`Select-String`）
- 消えると困るタスクスケジューラの仕事が残っているか

## 最後に

- 予定した検査IDの一覧と、実際に判定を出したIDを照合する。欠けがあれば「検査が完了していない」と報告する
- 報告は `report-template.md` の形で
