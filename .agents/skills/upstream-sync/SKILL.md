---
name: upstream-sync
description: Sync bggRGjQaUbCoE/PiliPlus into this fork's main branch — back up, fetch, review every new upstream commit, merge, resolve conflicts with the user block by block, run static checks, push to origin, then watch the Analyze workflow. Use when the user says "同步上游", "拉上游", "upstream sync", or asks to bring upstream changes into main.
---

# 上游同步

把 `upstream`（`bggRGjQaUbCoE/PiliPlus`）的 `main` 合进本 fork 的 `main`，合完推送并盯着 CI。

已定规则（不要自行更改）：

- `main` 是集成主线，上游走 `git merge --no-ff upstream/main`，**不加 `--ff-only`**。
- 上游新提交**全部**合进来，一条不漏。
- 冲突**逐块问用户**，绝不自动解、绝不丢弃任何一方的意图。
- 静态检查通过就**自动 `git push origin main`**（推的是 fork，不是上游）。
- 推送后看 `.github/workflows/analyze.yml` 的结果。
- 同步前留本地备份引用（不推远程）。本机没有 Flutter SDK，做不到本地编译。

## 1. 前置检查

```bash
git status --porcelain
git branch --show-current
git remote -v
```

- 工作区不干净：停下来，把未提交文件列给用户，问清是 stash、提交还是先处理——不要替用户动。
- 不在 `main`：`git switch main`（有本地改动就先问）。
- 确认 `upstream` 指向 `bggRGjQaUbCoE/PiliPlus`；缺了就 `git remote add upstream https://github.com/bggRGjQaUbCoE/PiliPlus.git`。
- 检查推送凭证能不能改 workflow 文件：

```bash
gh auth status 2>&1 | grep -i scope
```

没有 `workflow` 就**先停下来告诉用户**：`gh auth refresh -s workflow`（交互式，用户自己跑），否则等上游改了 `.github/workflows/*` 时整条 `main` 都推不上去。这一步不解决，后面所有工作都白做。

## 2. 备份

```bash
BASE=$(git rev-parse main)
git update-ref "refs/backup/sync-$(date +%Y%m%d-%H%M)" "$BASE"
```

`BASE` 和回滚命令（`git reset --hard <BASE>`）**留到最后报告里**，中途不要把 BASE 弄丢。
超过 90 天的老备份引用可以顺手提一句清理命令，但不要自己删。

## 3. 拉取

```bash
git fetch upstream --prune
git fetch origin --prune
```

本地的 `upstream/main` 引用可能已经过期几十个提交，**一律以 fetch 之后的结果算数**，不要拿 fetch 前的 `git rev-list` 结果报告给用户。

## 4. 逐条点评上游新提交

```bash
git rev-list --count main..upstream/main
git log --oneline --no-decorate main..upstream/main
```

为空就报告"上游无新提交"，跳到第 8 步的 CI 检查。

对每条提交：

```bash
git show --stat --format='%h %s%n%b' <sha>
```

改动不简单的（>50 行或碰了核心文件）读一次 diff。给出一张表，每条包含：

- sha + 标题
- 类型：功能 / 修复 / 依赖 / 构建配置 / CI / 文档 / 重构
- 一句话说明它改了什么
- 风险标记：`pubspec.yaml`（尤其 `environment.flutter`）、`pubspec.lock`、`android/`（Gradle/AGP/compileSdk/权限）、`ios/`、`.fvmrc`、原生插件或平台通道、对现有 API 的改名/删除

风险项单独列一段，说明"合进来会发生什么"（例如 Flutter 版本被抬到 4.x，而本机 SDK 仍按 `.fvmrc`、CI 用 `pubspec.yaml` 里的版本）。

## 5. 预判与本 fork 功能的冲突

```bash
git log --oneline --no-decorate upstream/main..main
```

拿到自己这边的提交（含 merge 提交），对每个功能分支算出改动文件：

```bash
git diff --name-only "$(git merge-base main origin/<feature-branch>)" origin/<feature-branch>
```

与第 4 步上游改动的文件求交集，交集非空就在报告里点名"这些功能大概率会冲突，冲突点在这些文件"。只是提醒，不要提前改代码。

## 6. 合并

```bash
git merge --no-ff upstream/main -m "chore(upstream): merge bggRGjQaUbCoE/PiliPlus main"
```

用户若要求不带方向键浏览、避免进入交互，用 `git --no-pager`。

### 有冲突时

**不要 `git checkout --ours/--theirs` 一把梭，不要自己下判断。** 步骤：

1. `git diff --name-only --diff-filter=U` 列出冲突文件。
2. 每个冲突文件用 `git --no-pager diff` 看冲突块（合并状态下 hunk 都在）。
3. 读懂两边意图：上游那边 `git log -1 --format='%h %s' <sha>` 和 `git --no-pager show` 看这次上游为什么这么改；自己这边 `git log --oneline $(git merge-base main upstream/main)..main -- <path>` 看自己的功能当初为什么这么写。
4. 用 `ask_user_question` **逐块**问：每个问题给出冲突文件+行号区间、上游现在的做法、自己功能要的做法、你推荐的解法（保留双方 / 取上游后重做自己的逻辑 / 取自己并适配上游新接口），并把推荐项放第一个。一次调用最多 4 个问题，多个冲突分多轮问。
5. 按答案改文件，`git add <file>`；全部解完 `git commit --no-edit`（或带上面那句 merge message）。
6. 用户要求放弃时：`git merge --abort`，把冲突清单和建议交回给用户，不动工作区。

### 没冲突也不等于合对了

Git 只报文本冲突。上游重写同一个函数、而自己的补丁是纯新增时，合并会「干净」通过，但语义可能已经错。合完必做：

```bash
git --no-pager diff --stat "$BASE" HEAD -- <自己功能碰过的文件>
git grep -n "<补丁里用到的每个符号>"
```

再逐个读出自己补丁改过的区块，确认改成 upstream 新写法之后逻辑仍然连贯（上游的变量改名、API 换调用方式、控制流重排都会让旧补丁静默失效）。

## 7. 静态检查（没有本地 SDK 也能做）

```bash
git --no-pager diff --stat "$BASE" HEAD -- pubspec.yaml pubspec.lock .fvmrc android ios macos windows linux
grep -n -A3 '^environment:' pubspec.yaml; cat .fvmrc
git --no-pager diff "$BASE" HEAD -- pubspec.yaml pubspec.lock | head -200
```

逐项确认并写进报告：

- `environment.flutter` 是否变了；`.fvmrc` 是否与它一致。变了就明确写"本机/M 需要装 X 版本，CI 会自动用 pubspec 里的版本"。
- `pubspec.lock` 里主版本号跳变的包（`+`/`-` 成对行里 x.y.z 的 major 不同），标注是否会影响到本 fork 功能用到的 API。
- Gradle/AGP/compileSdk/minSdk/签名配置变化。
- 本 fork 功能引用的符号是否还在：`git grep -n "<symbol>"`；上游删掉或改名了就是必须要跟进的破坏性改动，明确列为"下一步要修"。
- 如果 `command -v flutter` 恰好有输出，可以额外跑 `flutter pub get && flutter analyze --no-fatal-infos --no-fatal-warnings`，把结果并入报告；没有就跳过并说明是刻意跳过。

## 8. 报告 + 推送 + 看 CI

报告里必须有：合入的上游提交表、风险项、冲突处理摘要、静态检查结论、备份引用名、回滚命令（`git reset --hard <BASE>`）。

检查无致命问题后推送（不需要再问一次，已授权）：

```bash
git push origin main
```

然后看 CI（`gh` 不带 `-R` 可能解析到 `upstream` 仓库，必须显式指定 fork）：

```bash
gh run list --repo zidou-kiyn/PiliPlus --workflow=analyze.yml --branch=main --limit 1
gh run watch <run-id> --repo zidou-kiyn/PiliPlus --exit-status
gh run view <run-id> --repo zidou-kiyn/PiliPlus --log-failed
```

- 推送被拒 `refusing to allow an OAuth App to create or update workflow ... without workflow scope`：`gh` 的 token 缺 `workflow` scope。让用户跑 `gh auth refresh -s workflow`，不要自己改写历史去绕开（那样上游的 workflow 改动永远推不上去，问题会一直回来）。

- 失败就把报错摘要（文件:行 + 错误信息）贴出来，判断是不是上游带来的。
- workflow 还没生效（第一次推 `analyze.yml` 的那个推送不会触发）或查不到 run，就说明"下次推送才会触发"，别谎称 CI 通过。
- 自研功能的提交合进来后，还要看 `feature` 分支的那次 analyze 是否也过了：`gh run list --repo zidou-kiyn/PiliPlus --workflow=analyze.yml --branch=<feature> --limit 1`。
- 需要更强的验证时给用户命令：`gh workflow run build.yml -f build_android=true`，但不要自己跑（十几分钟且可能缺签名密钥）。
- 顺手看一眼 `git rev-list --left-right --count main...origin/main`，确认本地和远程一致。

失败需要撤回时，给出 `git reset --hard <BASE> && git push --force-with-lease origin main` 这条命令**让用户确认后再执行**——改写已推的 `main` 必须先问。

## 结束时汇报

按顺序：合了多少条上游提交、风险项、冲突怎么解的、备份引用和回滚命令、CI 结果、是否需要人工跟进（例如 Flutter 版本升级、上游删除的 API）。不要复述流程本身。
