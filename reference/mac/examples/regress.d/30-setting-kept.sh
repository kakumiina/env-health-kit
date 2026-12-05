# 例: アップデートで消えがちな設定の1行が残っているか
require npmrc-setting
file_contains npmrc-setting "$HOME/.npmrc" '^ignore-scripts=' "npm の後処理設定"
