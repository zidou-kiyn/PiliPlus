# PiliPlus fork rules

个人维护的 PiliPlus fork。`main` 是自己的可用版本，既要吃上游代码，也要装自己加的功能。

## 远程与分支

- `upstream` = `bggRGjQaUbCoE/PiliPlus`（只读，上游真源）
- `origin` = `zidou-kiyn/PiliPlus`（本 fork，可以推送）
- `main` 是**集成主线**：上游提交通过 `merge upstream/main` 进来，本地功能通过 `merge --no-ff feature/<slug>` 进来。任何本地提交都不推 upstream。
- 本地功能一律在 `feature/<slug>` 分支（从 `main` 切出）上做，验收后再 no-ff 合入 `main`。不要在 `main` 上直接改功能代码。
- 一个分支只装一个功能，不掺无关改动，这样分支可以整体 cherry-pick 到 `upstream/main` 提 PR。

## 流程入口

- 同步上游到 `main`：`/skill:upstream-sync`
- 新功能（从零实现，或从上游未合并的 PR/commit 摘取）：`/skill:feature-dev`

## 提交信息

英文 `type(scope): lowercase imperative subject`，例如 `fix(player): refresh expired playurl`，正文写为什么。

从上游 PR/commit 摘来的改动，正文末尾加 trailer：

```
Upstream-PR: #1234
Upstream-Commit: 0123abc
```

这样 `git log --grep "Upstream-PR: #1234"` 能查重。

## 仅存在于本 fork 的文件

`AGENTS.md`、`.agents/`、`.github/workflows/analyze.yml`。

准备上游 PR 时：从 `upstream/main` 新建分支，只 `git cherry-pick` 功能提交，不要把这些文件带过去。

## 本机环境

本机没有 Flutter/Dart SDK（`flutter`、`dart`、`fvm` 均不在 PATH）。不要凭空假设能本地编译；验证靠推送后 GitHub Actions 的 `Analyze` workflow。

`Analyze` 先跑 `lib/scripts/patch.ps1 android` 再 `flutter analyze`：项目用了 Flutter SDK 与 `material_ui` 包的补丁，不打补丁会报一整片 `undefined_class`/`extends_non_class`。本地若将来装好 SDK，也得先打补丁再分析。
