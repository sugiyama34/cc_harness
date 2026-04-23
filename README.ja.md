## 🌐 [English README here](README.md)

# Claude Code Harness

プライベートリポジトリで Claude Code を安全かつ自律的に運用するための、再利用可能なフック・スクリプト・ガードレールのセットです。**auto mode** での運用にも対応しています。

## 概要

### 機能

現在、以下の harness 機能が組み込まれています。

1. secret の commit 防止
1. `git commit --no-verify` の防止
1. allow list での command 実行許可
1. `git add .` / `-A` / `--all`（一括ステージ）の防止
1. 破壊的 git 操作の防止（force push、`main`/`master` への push、`gh pr merge --admin`）
1. ツール呼び出しの監査ログ（許可された呼び出し＋auto mode 分類器の拒否）

### 補助 Skills

また、以下の3種の skills が、Claude Code が自動的に呼び出せるよう設定されています。

1. `/lock-settings`: 編集不可とすべきファイルを登録する
1. `/report-hook-block`: command の不許可が厳しすぎる場合にその旨 Issue を立てる
1. `/report-doc-conflict`: markdown 系ファイルが互いに矛盾していた場合、その旨 Issue を立てる

### 設計原則

この harness は、以下の設計原則で構築されています。

1. **開発の自動化**: Claude Code がタスクを自律的に処理（auto mode を含む）
2. **シークレットの保護**: シークレットは絶対に読み出さない・プッシュしない
3. **Never-events 志向**: 壊滅的な操作（force push、`main` への push、admin merge、シークレット読み取り）には高い摩擦を、それ以外には低い摩擦を
4. **多層防御**: すべての never-event は、auto mode 分類器とは独立した機構で最低 1 つ以上カバー
5. **レビューは丁寧に実施**: PR のレビューは人間がしっかり行う
6. **プライベートリポジトリ**: プライベートリポジトリでの利用が前提（PR を最後の防壁とする。機微情報の commit & push を100% 防ぐ設計ではない）

多層防御モデルの詳細な根拠は [ADR-001](docs/adr/001-auto-mode-harness-defense-in-depth.md) を参照してください。

## 特徴

このハーネスでは、Claude Code に幅広いシェルコマンドを使わせることができます。ただし、すべて**許可リスト（allowlist）**ベースで動作し、OS レベルのサンドボックスとフックによるチェックと組み合わされます。明示的に許可しない限り、何も実行されません。許可したコマンドには、その使い方を正確に定義する必要があります。

このハーネスは、auto mode 下でも Claude Code が最小限の手動介入で動作できるよう、複数のレイヤーで保護を提供します：

- **コマンド許可リストの強制** — ハーネスの中核設計。`settings.json` でコマンドを許可すると、そのコマンドの使い方を許可リスト（`command-allowlist.sh`）にも定義しない限り、テストスイート（`settings_allowlist_sync.bats`）が失敗します。許可された使い方は正規表現でフィルタリングされます。複合コマンド（`cmd1 && cmd2 | cmd3`）は分割され、各セグメントが独立して検証されるため、許可コマンドと未許可コマンドを連結して許可リストを回避することはできません。
- **破壊的 git 操作のガード** — force push（`--force` / `-f` / `--force-with-lease` / `+refspec`）、`main` / `master` への直接 push（明示・現在ブランチ経由ともに）、`gh pr merge --admin`、一括 `git add .` / `-A` / `--all` をブロックします。破壊的トークンを含むシェルラッパー（`bash -c`、`eval`）は fail closed でブロックします。
- **シークレット漏洩防止** — Git の pre-commit フックがステージされた差分を API キー・トークン・認証情報についてスキャンします。Claude Code の PreToolUse フックは、機密ファイル名がステージされた commit をブロックします。`permissions.deny` とサンドボックスの `denyRead` によって、一般的なシークレット配置場所（`.env`、`*.pem`、`*.key`、`~/.aws`、`~/.kube`、`~/.netrc` など）の読み取り自体を事前に遮断します。
- **フックバイパスの防止** — `--no-verify` などの安全チェックを回避するフラグをブロックします。
- **ファイル保護** — セキュリティ上重要なファイル（フック、設定、`scripts/install-hooks.sh`、`.github/workflows/**`、`tests/hooks/**`）は、`permissions.deny` と OS レベルのサンドボックス `denyWrite` glob の両方でロックされます。
- **監査ログ** — `PostToolUse` フックが許可されたすべてのツール呼び出し（コマンド / ファイルパス / URL）を `docs/logs/audit/YYYY-MM-DD.jsonl`（gitignore 済み）に追記します。`PermissionDenied` フックは auto mode 分類器による拒否を記録します。ログへのシークレット流入を抑えるため、ファイル内容やコマンド出力は記録しません。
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
  hooks/                 Claude Code フックスクリプト
    lib/
      shell-parse.sh       共通パーサ：複合コマンドを未クォートの演算子で分割
    block-no-verify.sh     PreToolUse: git commit の --no-verify フラグをブロック
    block-add-all.sh       PreToolUse: `git add .` / `-A` / `--all` をブロック
    block-dangerous-git.sh PreToolUse: force push、main/master への push、`gh pr merge --admin` をブロック
    command-allowlist.sh   PreToolUse: 正規表現ベースのコマンド許可リスト（複合コマンド分割対応）
    prevent-secret-commit.sh  PreToolUse: 機密ファイル名がステージされたコミットをブロック
    log-tool-call.sh       PostToolUse: 許可されたツール呼び出しを監査ログに追記
    log-permission-denied.sh  PermissionDenied: 分類器による拒否を監査ログに追記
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
  001-auto-mode-harness-defense-in-depth.md — auto mode 向けの多層防御
docs/logs/audit/         ツール呼び出しの JSONL ログ（PostToolUse フックが書き込み、gitignore 済み）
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

[ADR-001](docs/adr/001-auto-mode-harness-defense-in-depth.md) に基づく、ソフト→ハードの 4 レイヤー構成：

| レイヤー | メカニズム | 役割 |
|---------|-----------|-----|
| 1 | `autoMode.environment`（`settings.local.json` 内の説明文） | auto mode 分類器に「何を信頼してよいか」を伝える。強制力はない — プロンプトインジェクションで書き換えられうる。 |
| 2 | `permissions.allow` / `ask` / `deny` | ツール呼び出しへの強いルール。`deny` は分類器の前に評価され、会話で迂回できない。 |
| 3 | `sandbox.filesystem`（`denyRead` / `denyWrite` / ネットワーク許可リスト） | Seatbelt / bubblewrap による OS レベルの強制。Claude の組み込みツールだけでなく、すべての Bash サブプロセスに適用される。 |
| 4 | PreToolUse / PostToolUse / PermissionDenied フック | 正規表現によるチェックと可観測性。権限ルールの glob では表現できない引数内容までパースできる。 |

すべての「never-event」（force push、`main` への push、`gh pr merge --admin`、シークレットパス読み取り、ロック済みファイル編集）は、auto mode 分類器とは独立した機構で最低 1 つ以上カバーされています。

このリポジトリにおける保護対象マッピング：

| 保護対象 | メカニズム |
|---------|-----------|
| Claude Code が実行する全 Bash コマンド | PreToolUse: `command-allowlist.sh`、`block-no-verify.sh`、`block-add-all.sh`、`block-dangerous-git.sh`、`prevent-secret-commit.sh` |
| すべての `git commit`（ユーザー・エージェント問わず） | Git pre-commit: 差分内容のシークレットパターンスキャン |
| セキュリティ重要ファイル | `permissions.deny` + サンドボックス `denyWrite` glob |
| シークレットファイルの読み取り | `permissions.deny` + サンドボックス `denyRead` glob |
| 可観測性 | PostToolUse + PermissionDenied → `docs/logs/audit/YYYY-MM-DD.jsonl` |

### CI ワークフロー

- **hook-tests.yml** — フック・設定・テストに変更がある PR で `bats tests/hooks/` を実行。
- **claude-code-review.yml** — すべての PR で Claude Code による自動コードレビュー。
- **claude.yml** — Issue や PR での `@claude` メンションに応答する Claude Code エージェント。

## ライセンス

[MIT](LICENSE)
