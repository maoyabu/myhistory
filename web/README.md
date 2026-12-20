# 世の中の出来事ストック（じぶん年表）

年ごとの「世の中の出来事」を AI で収集し、確認・修正して、公開したものだけをアプリへ配信する仕組みです。

```
GitHub Actions (毎日 / 手動) ─ AI収集 (Claude + Web検索) ─┐
                                                          ▼
Web管理画面 (Next.js) ── 確認・修正・公開/非公開 ──▶ Supabase (world_events)
                                                          │ status = published のみ
GitHub Actions (毎日 / 手動) ─ JSON書き出し ◀────────────┘
        │
        ▼
GitHub Releases (タグ world-event-stock) / MyHistory-WorldEventStock.json
        │
        ▼
アプリ: 年表の「世の中の動き」に表示（ジャンル・国内/海外で絞り込み）
```

## 出来事のデータ

| 項目 | 列 |
| --- | --- |
| タイトル | `title` |
| 起こった年（月・日は任意） | `year` / `month` / `day` |
| 国内・海外 | `scope` (`domestic` / `international`) |
| 大カテゴリー（複数可） | `genres`（キーは `lib/genres.ts`） |
| 要約 | `summary` |
| 情報のソース | `source_urls` |
| 画像（URLのみ保持） | `image_url` / `image_source_url`（出典ページ）/ `image_checked_at`。収集時と毎日の `npm run fill-images` でソースのページから自動取得（Wikipedia の代表画像 → og:image の順。AI は使わない）。編集画面で直接入力・再取得も可 |
| 自動タグ | `people`（人名）/ `regions`（地域）/ `countries`（国）/ `cities`（都市）/ `keywords` |
| 状態 | `status`: `draft`（未確認）/ `published`（公開）/ `hidden`（非公開） |

AI が集めた出来事は必ず `draft` で入ります。管理画面で確認して「公開」にしたものだけがアプリに配信されます。
AI の出力のうち、指定年と異なるもの・登録済みと重複するもの・検索結果で確認できるソース URL がないものは自動で除外されます（収集履歴の「メモ」に理由が残ります）。

## セットアップ

1. **Supabase** でプロジェクトを作成し、SQL Editor で `supabase/schema.sql` を実行。
2. `.env.example` を `.env.local` にコピーして値を設定。
   - Claude API: ローカルでは `ant auth login`（API キー不要）でも可。もしくは `ANTHROPIC_API_KEY`。
3. ローカルで起動: `npm install && npm run dev` → http://localhost:3005
4. **GitHub** リポジトリの Settings で設定:
   - Secrets: `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `ANTHROPIC_API_KEY`
5. **Vercel**（任意・どこからでも使う場合）: Root Directory を `web` にしてデプロイし、`.env.example` の値を環境変数に設定。
   `ADMIN_PASSWORD` は必須（未設定だと本番では開けません）。`GITHUB_DISPATCH_TOKEN`（Actions: Read and write）を設定すると、管理画面の「AI収集」「今すぐ配信」が GitHub Actions を起動します。

## 収集設定（管理画面 /settings）

| 設定 | 内容 |
| --- | --- |
| 予算（月額・円） | **最優先**。手動・定期とも、実行前に「今月の使用額＋次の1回の見込み」が予算を超えるなら実行しない。定期収集は「残り予算÷月末までの日数」の範囲で回数を決める |
| モデル | `claude-opus-5-5` / `claude-sonnet-5-5` / `claude-haiku-5-5` |
| 1回あたりの範囲 | 1回で集める最大件数と、定期収集の対象（年・ジャンル・国内/海外・今年分の更新間隔） |
| 1日あたりの回数 | 定期収集の上限（予算で更に絞られることがある） |
| 検索回数 | 1回の収集での Web 検索の上限 |
| プロンプトキャッシュ | ON/OFF（既定 ON。検索結果の読み直しを安くする） |

使用額は記録したトークン数からの推定です（`lib/pricing.ts`）。実際の請求は Claude Console の Usage で確認し、Console の Limits でも月の上限を設定しておくと安心です。

## 収集

- **定期**（`.github/workflows/collect-world-events.yml`、毎日 3:23 JST）: 今年分を30日ごとに更新し、残りは過去の年を新しい順に埋めていきます。
- **手動**: 管理画面の「AI収集」、または
  ```bash
  npm run collect -- --year 1985 --to-year 1989 --genre sports,movie --scope domestic
  ```
- **収集指示**（管理画面 /jobs）: ジャンルの代わりに指示文（例: 「オリコン年間シングルランキング上位10曲」）と年の範囲を登録します。登録前に回数・費用・完了までの日数を見積もり、登録後は「1年 × 国内/海外」ごとに1回ずつ、定期収集の中で新しい年から順に完了まで実行します。実行中の指示は通常のジャンル収集より先に、同じ1日の実行枠を使います。

費用の目安: Opus 5.5・検索8回で1件 約$1（プロンプトキャッシュなしの実測）。全ジャンル×国内外×80年分だと約2,600件になるので、収集設定の予算・モデル・範囲で調整してください。

## 配信

- `.github/workflows/publish-world-events.yml`（収集ワークフローの完了直後と、予備として毎日 5:47 JST。または管理画面「今すぐ配信」/ Actions から手動実行）
- 出力先: `https://github.com/maoyabu/myhistory/releases/download/world-event-stock/MyHistory-WorldEventStock.json`
  （プレリリースなので、アプリ本体のリリースの「latest」には影響しません）
- 配信内容は管理画面の `/stock` でプレビューできます。

## 旧「世の中の出来事」データの移行

1. アプリ（DEBUG ビルド）の 設定 > データ管理 >「旧『世の中の出来事』を書き出し（移行用）」で JSON を書き出す。
2. `npm run import-legacy -- ~/Downloads/MyHistory-WorldEvents-xxxx.json`
   - 下書き・ジャンル「トップニュース」で取り込まれます。確認してから公開してください。
   - 書き出しファイルには個人情報（プロフィール）も含まれます。リポジトリにコミットしないでください（`.gitignore` 済み）。
