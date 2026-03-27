## 🌐 [English README here](README.md)

# Claude Code Harness

プライベートリポジトリで Claude Code を安全かつ自律的に運用するための、再利用可能なフック・スクリプト・ガードレールのセットです。

## 概要

### 機能

現在、以下の3つの harness 機能が組み込まれています。

1. secret の commit 防止
1. `git commit --no-verify` の防止
1. allow list での command 実行許可

### 補助 Skills

また、以下の3種の skills が、Claude Code が自動的に呼び出せるよう設定されています。

1. `/lock-settings`: 編集不可とすべきファイルを登録する
1. `/report-hook-block`: command の不許可が厳しすぎる場合にその旨 Issue を立てる
1. `/report-doc-conflict`: markdown 系ファイルが互いに矛盾していた場合、その旨 Issue を立てる

### 設計原則

この harness は、以下の設計原則で構築されています。

1. **開発の自動化**: Claude Code がタスクを自律的に処理
2. **シークレットの保護**: シークレットは絶対にプッシュしない
3. **レビューは丁寧に実施**: PR のレビューは人間がしっかり行う
4. **プライベートリポジトリ**: プライベートリポジトリでの利用が前提（PR を最後の防壁とする。機微情報の commit & push を100% 防ぐ設計ではない）

## 特徴

このハーネスでは、Claude Code に幅広いシェルコマンドを使わせることができます。ただし、すべて**許可リスト（allowlist）**ベースで動作します。明示的に許可しない限り、何も実行されません。許可したコマンドには、その使い方を正確に定義する必要があります。

このハーネスは、Claude Code が最小限の手動介入で動作できるよう、複数のレイヤーで保護を提供します：

- **コマンド許可リストの強制** — ハーネスの中核設計。`settings.json` でコマンドを許可すると、そのコマンドの使い方を許可リスト（`command-allowlist.sh`）にも定義しない限り、テストスイート（`settings_allowlist_sync.bats`）が失敗します。許可された使い方は正規表現でフィルタリングされるため、コマンドを幅広く利用可能にしつつ、引数やフラグを厳密に制御できます。これにより、意図しないコマンドやコードの実行を防止します。
- **シークレット漏洩防止** — Git の pre-commit フックがステージされた差分を API キー・トークン・認証情報についてスキャン。Claude Code の PreToolUse フックがコミット前にステージされたファイル名を検査します。
- **フックバイパスの防止** — `--no-verify` などの安全チェックを回避するフラグをブロックします。
- **ファイル保護** — セキュリティ上重要なファイル（フック、設定、スクリプト）は権限拒否ルールと OS レベルのサンドボックスでロックされます。
- **PR ベースのレビューワークフロー** — すべての変更は Claude Code の自動レビュー付きプルリクエストを経由します。

## 使い方

### 1. テンプレートをクローン

```bash
git clone https://github.com/<your-org>/cc_harness.git my-project
cd my-project
```

### 2. CLAUDE.md を自分のプロジェクト用に書き換える

`CLAUDE.md` は Claude Code がプロジェクトを理解するために読むファイルです。プレースホルダーセクション（プロジェクト概要、技術スタック、プロジェクト固有のルール）を埋めてください。ハーネス関連のセクション（フック、Git ワークフロー、エラーメッセージ）は設定済みなので、そのまま使うことも、必要に応じて調整することもできます。

### 3. 前提ツールのインストール

```bash
# macOS
brew install jq bats-core

# Debian / Ubuntu
sudo apt-get update && sudo apt-get install -y jq bats
```

### 4. Git フックの設定

```bash
./scripts/install-hooks.sh
```

### 5. セットアップの検証

```bash
bats tests/hooks/
```

### 6. 開発開始

フィーチャーブランチを作成して作業を開始してください。ハーネスのフックと CI ワークフローが自動的に保護します。

## ディレクトリ構成

```
.claude/
  hooks/                 Claude Code PreToolUse フックスクリプト
    block-no-verify.sh     git commit の --no-verify フラグをブロック
    command-allowlist.sh   正規表現ベースのコマンドホワイトリスト（複合コマンド分割対応）
    prevent-secret-commit.sh  機密ファイル名がステージされたコミットをブロック
  skills/                Claude Code スキル定義
    lock-settings/         セキュリティ重要ファイルの変更をロック
    report-doc-conflict/   矛盾するドキュメントを GitHub Issue として報告
    report-hook-block/     過度に制限的なフックブロックを GitHub Issue として報告
  settings.json          権限、サンドボックスルール、フック登録
.githooks/
  pre-commit             ステージされた差分のシークレットパターンをスキャン
.github/workflows/
  claude.yml             Claude Code エージェント（@claude メンションに応答）
  claude-code-review.yml Claude Code による自動 PR レビュー
  hook-tests.yml         フックテストスイートの CI
scripts/
  install-hooks.sh       git core.hooksPath の設定
tests/hooks/             全フックの Bats-core テストスイート
docs/adr/                アーキテクチャ決定記録（ADR）
CLAUDE.md                Claude Code 用のプロジェクト指示（自分のプロジェクト用に書き換え）
```

## 仕組み

### コマンド許可リスト：許可してから、使い方を定義する

ハーネスの中核メカニズムです。ワークフローは以下の通りです：

1. **コマンドを許可する** — `settings.json` の `permissions.allow` に `Bash(<command>:*)` を追加。これで Claude Code がそのコマンドを使用できるようになります。
2. **許可する使い方を定義する** — `command-allowlist.sh` の `GOVERNED_PREFIXES` にコマンドプレフィックスを追加し、`ALLOWED_PATTERNS` に許可する形式の正規表現パターンを追加。これでコマンドの*使い方*を制御します。
3. **テストがリンクを強制する** — `settings_allowlist_sync.bats` が、許可された全コマンドにgoverned プレフィックスと少なくとも 1 つの許可パターンがあることを検証します。使い方を定義せずに権限だけ追加すると、**テストが失敗します**。

例えば、`gh pr create` は許可するが `gh pr merge --admin` は許可しない場合：

```
# settings.json — "gh pr" コマンドファミリーを許可
"Bash(gh pr:*)"

# command-allowlist.sh — 許可する形式を正確に定義
'^gh pr (create|checkout|comment|edit|ready)( |$)'
```

複合コマンド（`cmd1 && cmd2 | cmd3`）は自動的に分割され、各セグメントが独立して検証されます。これにより、許可されたコマンドと許可されていないコマンドを連結して許可リストを回避することを防止します。

### 多層防御

| レイヤー | 保護対象 | メカニズム |
|---------|---------|-----------|
| **PreToolUse フック** | Claude Code が実行する全 Bash コマンド | 正規表現ホワイトリスト + 機密ファイル名スキャン |
| **Git pre-commit フック** | すべての `git commit`（ユーザー・エージェント問わず） | 差分内容のシークレットパターンスキャン |
| **権限・サンドボックスルール** | セキュリティ重要ファイル | Edit/Write 拒否 + OS レベルの denyWrite |

### CI ワークフロー

- **hook-tests.yml** — フック・設定・テストに変更がある PR で `bats tests/hooks/` を実行。
- **claude-code-review.yml** — すべての PR で Claude Code による自動コードレビュー。
- **claude.yml** — Issue や PR での `@claude` メンションに応答する Claude Code エージェント。

## ライセンス

[MIT](LICENSE)
