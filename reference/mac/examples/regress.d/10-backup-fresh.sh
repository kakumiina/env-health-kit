# 例: 夜間バックアップが止まっていないか（36時間以内に更新されているか）
# 「成功っぽいログだけ出て、実際は何も書かれていなかった」事故が起きたら、こういう1件を足す
require backup-fresh
fresh_within backup-fresh "$HOME/Backups/latest.log" 36 "夜間バックアップ"
