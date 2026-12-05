# Codex（AGENTS.md）で使うとき

Codex は `~/.codex/AGENTS.md`（全プロジェクト共通）か、作業フォルダの `AGENTS.md` を読みます。
下のブロックをどちらかの末尾に貼ってください。`<このフォルダの場所>` は env-health を置いた場所に書き換えます。

---

```markdown
## 環境の健康診断（env-health）

「健康診断」「ヘルスチェック」「環境チェック」と言われたら、
<このフォルダの場所>/SKILL.md を読み、その手順どおりに進める。

- 検査リスト: Mac は <このフォルダの場所>/checklist/mac.md、Windows は <このフォルダの場所>/checklist/windows.md
- 採点: <このフォルダの場所>/scoring.md（60点満点）
- 報告の形: <このフォルダの場所>/report-template.md
- 読み取り専用。直さない。測れなかったものは UNKNOWN にして PASS にしない
```

---

## Claude Code で使うとき

このフォルダをまるごと次の場所に置けば、`/env-health` か「健康診断して」で動きます。

- Mac: `~/.claude/skills/env-health/`
- Windows: `%USERPROFILE%\.claude\skills\env-health\`

## どちらでもないエージェント

`SKILL.md` の本文（`---` で囲まれた部分より下）を、そのままチャットに貼って
「このフォルダのファイルを読んで健康診断して」と頼めば動きます。
