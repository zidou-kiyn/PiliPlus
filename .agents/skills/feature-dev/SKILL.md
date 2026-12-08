---
name: feature-dev
description: Build a feature in this PiliPlus fork — either implement it from the user's requirement or lift it from an unmerged upstream PR/commit — plan first, work on a feature/<slug> branch, commit in English conventional style, push the branch, and only merge into main after the user accepts. Use when the user wants a new feature, a change of behaviour, or says "摘这个 PR", "加个功能", "feature".
---

# 功能开发

在这个 fork 里做一个功能，从计划到可验收的分支。**不改上游，不直接提交到 `main`。**

已定规则（不要自行更改）：

- 一个功能一个分支：`feature/<slug>`，从 `main` 切出。
- 先出计划，用户确认后才写代码。
- 提交信息英文 `type(scope): lowercase imperative subject`，正文写为什么。
- 摘上游 PR/commit 时加 trailer `Upstream-PR: #1234` 或 `Upstream-Commit: <sha>`。
- 做完 **push 分支就停**，等用户验收；用户说"合入"才 `git merge --no-ff` 进 `main` 并推送。
- 保持分支能整体 cherry-pick 到 `upstream/main` 提 PR：不掺无关改动，不带 fork 专属文件（`AGENTS.md`、`.agents/`、`.github/workflows/analyze.yml`）。

## 1. 弄清需求和入口

两种入口，先判断是哪种：

**A. 用户描述的功能**——把他的需求复述成 2-4 条可验证的行为，明确指出哪些是猜测、哪些必须问他（例如默认值、开关放哪、是否影响所有平台）。

**B. 摘上游已有的 PR/commit**——用户给 PR 号、链接或 sha 时：

```bash
gh pr view <n> --repo bggRGjQaUbCoE/PiliPlus --json number,title,state,author,body,files,commits,mergeable
gh pr diff <n> --repo bggRGjQaUbCoE/PiliPlus
```

先查重，别重复摘：

```bash
git log --oneline --grep "Upstream-PR: #<n>"
git log --oneline --grep "Upstream-Commit: <sha>"
```

再判断这个 PR 落地的难度：改了哪些文件、依赖的上游代码在本 fork 的 `main` 里是否已经存在（`git grep` 一下 PR 里出现的符号）、PR 是否已在上游合并（`state`）。如果它依赖的上游提交还没进本 fork，先告诉用户"需要先同步上游"，再决定是否继续。

## 2. 定位代码

用 `ffgrep`/`ffind`/`read` 找到真正要改的位置：相关页面、provider/bloc、请求层、设置项、i18n 资源、平台分支（`lib/pages`、`lib/http`、`lib/utils`、`assets` 等按实际仓库结构）。读够再动手，不要凭猜写。

## 3. 出计划，等确认

用 `ask_user_question` 确认（一次最多 4 个问题，把真正影响实现的放前面），并在正文里先给出计划：

- 改动清单：文件 + 每个文件改什么
- 实现方式与关键取舍（有没有更简单的做法）
- 影响面：哪些页面/平台/存量的本地功能会受影响
- 需要用户拍板的点（命名、默认值、是否加设置开关、是否复用已有组件）
- 验证方式：本地没有 Flutter SDK，验证靠推送后的 `Analyze` workflow；说明哪些逻辑你无法自动验证

计划没被确认前不要写业务代码。

## 4. 开分支实现

```bash
git switch main
git switch -c "feature/<slug>"
```

`<slug>` 用小写连字符、说清功能，例如 `feature/playurl-refresh`、`feature/custom-danmaku-filter`。

- 只改计划里列的东西。发现必须顺手改的，先问。
- 跟随周围代码风格；不重构没被要求的部分。
- 需要新依赖时先问（会动 `pubspec.yaml`/`pubspec.lock`，同步上游时是高风险文件）。
- 需要多步验证的逻辑尽量留在可测的纯函数里；能加 `test/` 用例就加。

## 5. 提交

一个功能一到几个有意义的提交，**不要**把"改 typo"这类和功能混在一起：

```bash
git add <明确列出的文件>
git commit -m "feat(player): add playurl expiry auto refresh" -m "<为什么这么做，取舍是什么>"
```

摘取上游的提交，在正文末尾加 trailer：

```
Upstream-PR: #1234
```

（写在 `-m` 的第二段里。）

## 6. 自查 + 推送

```bash
git --no-pager diff --stat main...HEAD
git --no-pager diff main...HEAD
```

逐文件看一遍 diff，确认没有调试代码、没有大文件、没有 secrets、没有动 fork 专属文件。有 `command -v flutter` 输出就跑 `flutter analyze --no-fatal-infos --no-fatal-warnings`；没有就说明是刻意跳过。

```bash
git push -u origin "feature/<slug>"
gh run list --repo zidou-kiyn/PiliPlus --workflow=analyze.yml --branch "feature/<slug>" --limit 1
```

推送后报告：分支名、提交列表、改了哪些文件、验收要点（用户点什么能看到效果）、CI 结果（拿不到 run 就如实说）。**到此停下，不动 `main`。**

## 7. 合入（用户说"合入/验收通过"之后）

```bash
git switch main
git merge --no-ff "feature/<slug>" -m "feat(scope): <一句话>"
git push origin main
```

冲突时按 `upstream-sync` 的方式处理：逐块问用户，不要一把梭。没有冲突也不等于合对了——`main` 已被上游改写的函数里，你的补丁可能静默失效：合并后重新读自己改动过的区块，并用 `git grep` 确认补丁用到的符号都还在。合完报告：merge 提交 sha、`main` 已推送、`Analyze` 结果。

推 `main` 时如果被拒 `without workflow scope`，是 `gh` token 缺 scope，让用户跑 `gh auth refresh -s workflow`，不要为了绕开而改写历史。

## 8. 回报上游（用户要求时）

```bash
git switch -c "upstream/<slug>" upstream/main
git cherry-pick <功能提交...>
```

只挑功能提交，不包含 `AGENTS.md`、`.agents/`、`analyze.yml`。然后 `gh pr create --repo bggRGjQaUbCoE/PiliPlus --head zidou-kiyn:<branch> ...`，创建 PR 前先让用户过一遍标题和正文。合并策略、是否开 draft 按用户意思。
