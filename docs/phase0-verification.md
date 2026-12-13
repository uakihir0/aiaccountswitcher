# Phase 0 技術検証チェックリスト

設計書 §23 の最重要検証:「ChatGPT 認証済みの Codex に対して、`config.toml` の変更と再起動だけで Bedrock に切り替え、その後 ChatGPT に再ログインなしで戻れること」。

## 事前に確認済みの事実 (2026-12-13, 開発機)

| 項目 | 結果 |
| --- | --- |
| Codex デスクトップアプリの実体 | `/Applications/ChatGPT.app`、Bundle ID `com.openai.codex` (名称は Codex ではない → Bundle ID ベースの検出が必須) |
| Bedrock Runtime 利用中の ChatGPT 認証 | `codex login status` → `Logged in using ChatGPT`。`auth.json` の `auth_mode = chatgpt` が残っている → Bedrock 利用中も ChatGPT 認証は保持される見込み |
| `model_providers.<id>.aws` | 公式スキーマに `profile` / `region` / `auth_refresh` / `credential_export` がある |
| 切り替え差分 | `cps plan chatgpt` の結果を Python `tomllib` で検証 → 変わるのは `model_provider` / `model` / `model_reasoning_effort` (/ `web_search`) のみ、MCP・plugins・projects は不変 |
| AWS 認証 | `cps aws-check runtime` で STS 成功 (SSO プロファイル) |

## 手動検証手順 (Codex が再起動されます)

```bash
swift build && alias cps=.build/debug/cps

cps status                     # 現在: Amazon Bedrock Runtime
cps plan chatgpt               # 差分のドライラン
cps switch chatgpt             # Codex 終了 → config 更新 → 再起動
```

1. [ ] Codex がログイン画面を出さずに起動する (再ログイン不要)
2. [ ] 新規セッションで推論できる (ChatGPT サブスク)
3. [ ] 既存セッション (Bedrock で作成) が一覧に見える / 開ける / 続きを推論できるか記録
4. [ ] Codex 側でモデルを変えた場合、`config.toml` に書き込まれるか確認

```bash
cps switch runtime             # Bedrock Runtime に戻す (直前の model / effort を復元)
```

5. [ ] 新規セッションで推論できる (Bedrock)
6. [ ] ChatGPT で作ったセッションの可視性 / 継続可否を記録
7. [ ] `cps switch chatgpt` を再度実行し、再ログインが不要なままであること
8. [ ] `codex login status` が常に `Logged in using ChatGPT` のままであること
9. [ ] Codex 終了時/起動時に Codex 自身が `config.toml` を書き換えていないか (`cps backups` と差分比較)
10. [ ] Codex 終了後もバックグラウンドプロセス (app-server 等) が残り、古い設定を使い続けないか

## 未解決事項 (要実機確認)

- Codex 終了時に「実行中タスクがある」確認ダイアログが出るか (出る場合、`quitTimeoutSeconds` 内に応答しないと切り替え中止になる)
- `web_search = "disabled"` が Runtime で必須か (現在の Runtime 設定には無い)
- 再起動不要の切り替え (App Server API) の有無 → Phase 7
