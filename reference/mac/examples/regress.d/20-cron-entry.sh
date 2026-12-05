# 例: 消えると困る cron の行が残っているか（コメントアウトされていないか）
require snapshot-cron
cron_has snapshot-cron 'tmutil thinlocalsnapshots' "ローカルスナップショット掃除のcron"
