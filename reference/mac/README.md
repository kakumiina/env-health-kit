# Mac 用 参考実装

`checklist/mac.md` の項目をシェルスクリプトにしたものです。使わなくても健康診断はできます。
エージェントに毎回コマンドを考えさせるより速く、結果がぶれません。

## 動かす

```bash
bash reference/mac/scripts/check.sh     # H1〜H5（約1〜2分。終わるとまとめて表示）
bash reference/mac/scripts/regress.sh   # H6 回帰チェック
```

どちらも読み取り専用です（前回比の記録 `~/.local/state/env-health/` だけ書きます）。
末尾に「検査完了チェック」と「前回比（悪化・改善）」が出ます。

## 設定（任意）

```bash
mkdir -p ~/.config/env-health/regress.d
cp reference/mac/config.example.sh   ~/.config/env-health/config.sh
cp reference/mac/ignore.example.json ~/.config/env-health/ignore.json
```

- `config.sh` — 見るCLI、秘密ファイルの場所、ローカルサービスのURL、しきい値
- `ignore.json` — 正体が分かった待ち受けポート、わざと切っている FileVault の理由
- `regress.d/*.sh` — 回帰チェックを1ファイル1件で。例は `examples/regress.d/`

## 回帰チェックの足し方

事故が起きて直したら、その場で1件足します。

```bash
# ~/.config/env-health/regress.d/40-report-written.sh
require weekly-report
fresh_within weekly-report "$HOME/reports/latest.md" 192 "週次レポートの自動作成"
```

使える部品は `fresh_within`（更新時刻）・`file_contains`（必要な1行）・`cmd_exists`・`cron_has`、
自分で判定するなら `regress_pass` / `regress_fail` / `regress_warn` / `regress_unknown` / `regress_skip`。
**`require <id>` を先に書く** と、その検査が途中で黙って飛ばされたときに「検査未完了」で気づけます。
