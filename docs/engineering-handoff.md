---
title: AgentIME Engineering Handoff
sop:
  - Before adding AI or prompt-ranking behavior, finish the IME foundation pass described in `docs/engineering-handoff.md`.
  - Treat prompt templates and AI results as candidate sources layered on top of normal IME behavior, not as replacements for normal typing.
  - Any change to Backspace, Esc, Enter, Space, or arrow keys must be validated against `docs/macos-ime-pitfalls.md`.
---

# AgentIME Engineering Handoff

这份文档给下一个接手工程师使用。目标不是解释每一行代码，而是交代当前系统边界、已经踩过的坑、下一阶段该补齐的输入法基础能力，以及之后 AI/Prompt 层应该如何接入。

仓库位置：

```text
<agent-ime repo root>
```

当前产品判断：

AgentIME 要先成为一个可靠的 macOS 输入法，再成为一个 Prompt/AI 输入法。Prompt 模板、意图缓存、BYOK、上下文感知都应该作为候选来源叠加到正常输入体验上，不能替代拼音、英文、候选编辑、翻页、标点、模式切换这些基础能力。

当前代码基线：

```text
a4be973 fix(input): keep preedit out of host text
d13ad4b fix(input): harden composition editing
deef4f8 docs(knowledge): record macos ime pitfalls
d1dd21c fix(input): keep backspace inside composition
c71d5d0 fix(input): stabilize ime editing and paging
```

这几次提交的方向是正确的：把宿主 marked text 造成的误提交问题收敛到 panel-owned preedit，把 Secure Input pass-through 记录成规则，并把 Backspace、候选分页、候选密度、Rime prefix 查询逐步拉到可用状态。但用户最新手测仍然证明 Backspace 路径没有完全收敛，所以不能把当前状态当成已完成输入法。

## 1. 当前现状

AgentIME 现在已经不是纯 demo。它已经有一个可安装、可切换、能调用 Rime 的 macOS 输入法骨架。

已完成能力：

- 原生 macOS 输入法宿主：Swift + InputMethodKit。
- Rust 核心：模板配置、匹配、展开、使用频次排序。
- Rust FFI：提供 C ABI 给 Swift 调用，并桥接 Rime。
- 中文输入：已集成 Rime，当前默认 schema 是 `luna_pinyin_simp`。
- 候选混排：Rime 中文候选、英文原文候选、Prompt 模板候选可以出现在同一个候选面板。
- Prefix 能力：Rime 查询已经做了候选预取和若干补全尝试，目标是支持 `cesh` 推到 `测试`、`wm` 推到 `我们` 这类输入。
- 自定义候选面板：已有 composition bar、候选列表、`space` 默认候选提示、紧凑/舒适布局。
- 基础配置：已有 JSON-backed settings 和一个 macOS 设置窗口入口。
- 安装包：已有 dev pkg 构建脚本和 bundle 验证脚本。

重要路径：

```text
macos/AgentIME/Sources/InputController.swift
macos/AgentIME/Sources/CandidatePanel.swift
macos/AgentIME/Sources/InputSettings.swift
macos/AgentIME/Sources/InputSettingsWindowController.swift
macos/AgentIME/Sources/RustBridge.swift

crates/agent_ime_core/src/
crates/agent_ime_ffi/src/lib.rs
crates/agent_ime_ffi/src/rime.rs

specs/001-macos-template-ime/PRODUCT.md
specs/001-macos-template-ime/TECH.md
specs/001-macos-template-ime/VALIDATION.md

docs/macos-ime-pitfalls.md
docs/config.md
docs/release.md
```

当前安装包通常在：

```text
target/dist/AgentIME-dev.pkg
```

常用验证命令：

```bash
./scripts/build-macos-host.sh
./scripts/verify-app-bundle.sh target/macos/AgentIME.app
cargo fmt --all -- --check
cargo test -p agent_ime_ffi --test rime -- --nocapture --test-threads=1
./scripts/package-dev.sh --skip-build
```

## 2. 当前核心架构

当前架构可以按三层理解。

第一层是 macOS IME 宿主。Swift 负责 InputMethodKit 生命周期、按键路由、候选窗口、系统菜单、设置窗口、安装后的运行时行为。这里最关键的文件是 `InputController.swift`。

第二层是本地确定性输入引擎。Rust core 负责模板模型、配置加载、trigger/alias/prefix 匹配、模板展开、使用频次排序。Rust FFI 负责把这些能力暴露给 Swift，并把 Rime 候选转换成 AgentIME 候选模型。

第三层是候选来源。现在已有三类来源：

- Rime 中文候选。
- 原文/英文候选。
- Prompt template 候选。

之后 AI 也应该是候选来源之一，而不是单独接管输入法状态。推荐的长期形态是一个稳定的 candidate pipeline：

```text
composition
  -> local candidate sources
      -> rime
      -> original text
      -> prompt templates
      -> local usage memory
  -> optional async candidate sources
      -> AI suggestions
      -> context-aware prompt recommendations
  -> rank
  -> render
  -> explicit commit
```

这个边界很重要。输入法状态必须由 IME 宿主掌控；候选来源只提供候选，不直接修改宿主输入框。

## 3. 已经踩过的关键坑

这些坑必须读 `docs/macos-ime-pitfalls.md`，这里只记录对后续实现影响最大的结论。

### 3.1 Host marked text 不可靠

早期实现会把 composition 同步成宿主 marked text。这样更接近系统输入法，但在部分宿主里会出现严重问题：用户输入 `shuru` 后按 Backspace，宿主可能提交旧的 inline marked text，导致 `shur` 直接落进真实输入框，候选面板消失。

当前实现选择了 panel-owned preedit：

- composition 只显示在 AgentIME 自己的候选面板里。
- 宿主输入框只在明确 commit 时收到文本。
- Backspace 编辑 composition，不再调用 `setMarkedText`。
- `Enter` 提交原文。
- `Space` 提交默认候选，若没有合适候选则提交原文加空格。

这是一个工程取舍。它牺牲了部分 native inline preedit 的感觉，但换来更稳定的跨应用行为。后续如果要恢复 inline marked text，必须做 per-app allowlist 或 host capability 检测，不能全局打开。

### 3.2 Candidate panel 不是 composition state

composition 是输入法状态的事实来源。候选列表只是当前 composition 的展示结果。

因此：

- composition 非空时，候选面板应该继续显示。
- 即使没有可选候选，也应该显示 composition bar。
- Backspace 删除到仍非空时，不能退出候选编辑态。
- Esc 取消 composition，不能继续把 Esc 传给宿主应用。

用户最近反复卡住的问题就是这里：Backspace 在有 composition 时仍然会在某些路径退出候选态，或者把部分字母落到真实输入框。当前实现已引入统一 composition state 和 panel-owned cursor 来收敛这条路径，但仍必须按测试矩阵完成手测后才能把风险关闭。

### 3.3 Secure Input 和登录界面必须 pass-through

在 macOS 登录界面、密码框、Secure Event Input 场景里，候选框可能不可见，InputMethodKit 行为也可能和普通 app 不一样。AgentIME 在这些场景里不能尝试展示候选，也不能要求用户按回车提交每一个字母。

当前原则：

- 检测 `IsSecureEventInputEnabled()`。
- Secure Input 下不进入自定义 composition。
- 普通 ASCII 直接交给宿主。
- 登录可靠性优先级高于中文输入和 Prompt 输入。

## 4. 当前未完成的问题

这里按优先级写，不按实现难度写。

### P0: Backspace 仍需手工矩阵验证

用户当前仍观察到：在候选面板打开、composition 为 `shuru` 时，按 Backspace 会退出候选态，并把前几个字母直接落进真实输入框。

理想行为：

```text
shuru + Backspace -> shur，候选面板仍然打开
shur  + Backspace -> shu，候选面板仍然打开
...
s     + Backspace -> 空 composition，候选面板关闭
```

当前实现要求：

- 所有 Backspace 入口必须收敛到同一个状态转移函数。
- 需要检查 `handle(_:client:)`、`inputText(_:key:modifiers:client:)`、`didCommand(by:client:)` 三条路径。
- 对 Backspace、Esc、Enter、Left/Right 这类宿主可能分流的特殊键，`handle(_:client:)` 和 `didCommand(by:client:)` 都必须路由到同一套状态转移；不同 host 走任一路径时行为都要一致。
- 只要 composition 非空，Backspace 必须被 IME 消费。
- 删除应该按用户可感知字符处理，不能按 UTF-8 byte。
- 删除后即使 Rime 没有候选，也要保留 composition bar。

验收：

- TextEdit、Warp terminal、浏览器输入框、Electron app 都要测。
- 连续 Backspace 不得把部分拼音落进真实输入框。
- composition 清空前，候选面板不得消失。

### P0: 输入法基础交互要对齐主流产品

当前只完成了部分按键协议。下一步要补齐完整交互，并把默认行为和可配置项区分清楚。

建议先定一个明确默认：

- `Backspace`：composition 非空时删除 cursor 前一个用户可感知字符并由 IME 消费；删除后仍非空则保持候选面板可见，删空才关闭。
- `Esc`：取消 composition，不影响宿主，不继续传给宿主应用。
- `Enter`：提交原文。
- `Space`：提交当前高亮默认候选；如果没有候选，提交原文加空格。
- 数字键：选择对应候选。
- `PageUp/PageDown`：候选翻页。
- `[`/`]`、`-`/`=`：候选翻页，作为 PageUp/PageDown 的轻量替代；具体启用组合应由配置控制。
- `Up/Down`：移动高亮候选。
- `Left/Right`：默认移动 composition cursor，不做候选翻页。

`Left/Right` 当前曾被设为翻页，但主流输入法里它也常用于 composition 内移动光标。建议下一阶段把这件事产品化：

- 默认采用主流编辑语义：`Left/Right` 移动 composition 光标。
- 候选翻页交给 `PageUp/PageDown`、`[`/`]`、`-`/`=`。
- 保留一个 settings 选项，允许用户把 `Left/Right` 改回候选翻页。

这会让用户在输入中途改字更自然，也为后续完整编辑能力打基础。

### P0: Composition 内光标编辑仍需手工矩阵验证

当前实现已支持 composition cursor、Left/Right 光标移动、中间插入、
Backspace 删除 cursor 前字符、Forward Delete 删除 cursor 后字符，以及
composition bar cursor 渲染。成熟输入法还需要用真实 host 行为确认这些状态
转移在 TextEdit、浏览器、终端和 Electron app 中一致。

已补的能力：

- composition 内 cursor index。
- `Left/Right` 移动 cursor。
- Backspace 删除 cursor 前一个字符。
- Delete 删除 cursor 后一个字符。
- 普通输入插入到 cursor 位置。
- composition bar 能显示 cursor 位置。
- 候选查询基于完整 composition，而不是只基于尾部。

实现注意：

- Swift `String` 不能用 byte offset。
- composition cursor 应该存 `String.Index` 或一个封装后的 grapheme index。
- CandidatePanel 需要能渲染 preedit text + cursor。

### P0: Prefix 预测能力要稳定

用户期望 `cesh + Space` 能出 `测试`，也期望 `cesh` 输入到一半时就看到 `测试` 候选。现在实现已有一些 Rime prefix/abbreviation 补全，但还不能算稳定。

要补的能力：

- 对 incomplete pinyin 做可解释、可测试的补全策略。
- 对首字母缩写做稳定候选，如 `wm` -> `我们`。
- 对中文常用词、英文原词、Prompt template 做统一排序。
- 给 Rime prefix 查询加单测和 fixture，避免只靠手测。

边界：

- 不要手写完整拼音转换引擎。
- 可以用 Rime schema、Rime reverse lookup、预取候选和本地轻量索引补足 prefix 能力。
- 如果要增加本地索引，必须能解释它和 Rime user dictionary 的关系。

### P1: 配置面板要完整

现在有设置入口，但不是完整输入法配置中心。

应该补齐：

- 候选个数。
- 候选密度。
- 翻页按键。
- 中英模式。
- 全角/半角。
- 中文/英文标点。
- 简体/繁体。
- schema 选择，如全拼、双拼、五笔、笔画。
- 模糊音设置，如 `zh/z`、`ch/c`、`sh/s`、`n/l`、`en/eng`。
- Prompt template 开关与优先级。
- 使用历史/记忆开关、清空按钮、保留周期。
- 日志和诊断导出。

设置项要分层：

- 输入基础设置：影响普通打字体验。
- 候选排序设置：影响列表密度和默认候选。
- Prompt 设置：影响模板候选。
- AI/隐私设置：涉及联网、上下文、Key、缓存。

### P1: 隐私安全的诊断与手测证据

输入法 bug 很依赖宿主 app 和 IMK 分发路径，下一步需要一个可复制的诊断工作流，而不是靠口述复现。

诊断只应该采集工程证据：

- host app 类别或 bundle id，但仅限 password/login 场景之外且 Secure Event
  Input 未开启时；password/login 场景必须先确认 macOS 正在报告 Secure Event
  Input，否则诊断保持关闭。
- Secure Input 是否开启。
- 按键入口：`handle(_:client:)`、`inputText(_:key:modifiers:client:)`、`didCommand(by:client:)`。
- 规范化按键名和 modifier flags。
- composition 是否为空、cursor 位置、composition 长度。
- 候选数量、当前页、当前高亮 index。
- 相关设置快照，如候选数、密度、兼容翻页开关、诊断开关。

当前实现用 `diagnostics_enabled` 显式打开诊断；默认关闭，只保留内存环形缓冲，菜单可复制或清空报告。开启后也不得记录：

- 用户正在输入的原始 composition 文本。
- 已提交文本、候选正文、Prompt template body。
- 密码、Secure Input 内容、剪贴板、选中文本、宿主输入框上下文。
- API Key、模型配置里的 secret、绝对本机路径。

手测报告要能回答两个问题：某个物理键到底走了哪条 IMK 路径，以及状态转移后有没有误提交到宿主。尤其要覆盖 plain Left/Right、Shift+Left/Right、Command/Option/Control + Arrow，因为 modified arrow 可能不走普通字符路径。

### P1: 用户词库和学习能力

主流输入法必须有自己的用户学习。

要补的能力：

- 用户词库导入/导出。
- 手动加词。
- 删除候选或降权候选。
- 使用频次更新。
- 按 app 或上下文做局部排序。
- 清空学习数据。

这里要特别注意 Prompt template 和普通词库的边界。模板是显式短语/命令候选，用户词库是普通语言输入候选。两者可以共用 ranking pipeline，但不应该混用存储模型。

### P1: 安装、升级、卸载要可靠

当前 dev pkg 能构建，但用户已经遇到过“设置里能看到，输入法菜单里看不到”的问题。macOS 输入法注册缓存很复杂，安装逻辑需要更工程化。

要补的能力：

- 一键安装脚本。
- 一键彻底卸载脚本。
- 安装后验证：bundle path、Info.plist、input source registration、菜单可见性。
- 升级时保留用户配置和 Rime user data。
- 回滚路径。
- 失败时给出具体诊断，不只显示“安装失败”。

## 5. 推荐实现顺序

下一位工程师建议按这个顺序推进。

### 阶段 1: 收敛 IME 状态机

目标：把 composition、cursor、candidate cache、panel visibility、host commit 之间的关系写清楚。

需要做：

- 抽出一个小的 composition state 模块，至少让 `InputController` 不再散落修改状态。
- 所有特殊键走统一 reducer。
- Backspace、Esc、Enter、Left/Right 的修复要同时覆盖 `handle(_:client:)` 和 `didCommand(by:client:)`，因为不同 host 可能分发到不同入口。
- 明确哪些事件会 commit host text，哪些只更新 panel。
- 给 Backspace、Esc、Enter、Space、Arrow 做状态机级测试或可执行手测脚本。

验收：

- Backspace 问题消失。
- Esc 不影响宿主。
- composition 非空时，panel 不会因为候选为空而消失。
- 所有 commit 只发生在显式提交路径。

### 阶段 2: 补齐主流输入法交互

目标：让它像一个正常输入法，而不是只能“选模板”。

需要做：

- composition 内光标编辑。
- 翻页键协议。
- 候选高亮和默认 commit 提示。
- 中英切换。
- 标点模式。
- 全半角。
- 简繁切换。
- schema 切换。

验收：

- 用户可以输入一半、移动光标、删改、继续输入。
- 候选列表能稳定翻页。
- 英文单词、中文词、Prompt 候选都能共存。
- 默认行为不会意外展开 Prompt template。

### 阶段 3: 补齐词库、学习、配置

目标：让输入体验可以长期使用，而不是每次都像新安装。

需要做：

- 用户词库管理。
- 候选删除和降权。
- 使用频次学习。
- settings UI 完整化。
- 日志和诊断。
- per-app 配置基础。

验收：

- 常用词排序会变好。
- 错候选可以删除或降权。
- 用户能在 UI 里改配置，不需要手动编辑 JSON。
- 出问题时能导出可读日志。

### 阶段 4: 再做 Prompt/AI

只有前三个阶段稳定后，才建议把 AI/Prompt 做成主体验。否则 AI 会掩盖基础输入法 bug，最后很难定位。

## 6. Prompt Template 后续设计

Prompt template 的定位应该类似“用户自定义短语 + 命令模板”，不是聊天机器人。

最小模型：

```text
id
title
trigger
aliases
description
tags
body
variables
scope
enabled
ranking_weight
```

交互原则：

- 输入 `review` 或 `revie` 时，Prompt template 作为候选出现。
- Template 不应该被空格默认触发，除非用户明确配置。
- Template 需要显式选择，例如数字键、鼠标、快捷键。
- Commit 后插入展开后的完整 prompt。
- 原文输入始终可提交。

模板展开建议支持：

- 静态文本。
- 变量占位，如 `{selection}`、`{clipboard}`、`{app}`。
- 可选片段。
- 多段组合。
- scope，例如全局、某个 app、某类工作区。

配置 UI 应该包括：

- 模板列表。
- 新建/编辑/删除。
- trigger 和 alias 校验。
- 预览展开结果。
- 启用/禁用。
- 导入/导出。
- 与普通词库分离的排序控制。

## 7. AI/BYOK 后续设计

AI 能力建议分三步接入，不要一开始就做全自动。

### 7.1 BYOK 配置

BYOK 是 AI 能力的前置。

需要支持：

- Provider 类型：OpenAI-compatible、本地模型、未来可扩展 provider。
- Base URL。
- API Key，必须进 macOS Keychain，不能明文写 JSON。
- Model。
- Timeout。
- 是否允许联网。
- 是否允许发送上下文。
- 测试连接。
- 清空 key。

默认应该是关闭状态。没有配置 key 时，输入法不能发网络请求。

### 7.2 Intent Cache 和本地记忆

Intent cache 很适合这个产品，但必须边界清楚。

可以缓存：

- 用户选择过的 Prompt template。
- trigger 到 template 的使用频次。
- app scope 下的偏好。
- 最近输入意图的本地摘要。

不应该默认缓存：

- 密码框内容。
- Secure Input 内容。
- 未经用户授权的选中文本。
- 大段宿主上下文。

配置项：

- 开关。
- 保留周期。
- per-app 开关。
- 清空全部。
- 查看占用和最近更新。
- 隐私说明。

### 7.3 AI 候选生成

AI 候选应该是异步候选来源。

要求：

- 不阻塞打字。
- debounce composition。
- 如果 composition 已变化，丢弃旧请求结果。
- 有超时。
- 网络失败静默降级，但诊断里可见。
- 候选上有明确 AI 标记。
- 选择 AI 候选才 commit，不自动替换用户输入。

推荐数据流：

```text
composition changed
  -> local candidates update immediately
  -> optional AI request starts after debounce
  -> response returns with request id
  -> if request id still matches current composition
       merge AI candidates
       refresh panel
     else
       discard
```

AI 排名不应该直接压过本地高置信候选。推荐默认排序：

1. 精确 Rime/普通输入候选。
2. 精确 Prompt trigger。
3. Prefix Prompt trigger。
4. 使用历史提升的候选。
5. AI 推荐候选。

这个顺序可以配置，但默认要保守。

### 7.4 上下文感知

上下文感知应该晚于 BYOK 和 intent cache。

可以逐步接入：

- 当前 app bundle id。
- 当前输入框类型。
- 选中文本。
- 剪贴板。
- 周围文本。
- 当前工作目录或终端上下文，若宿主允许。

约束：

- 每个上下文来源都要单独授权。
- Secure Input 下全部禁用。
- 默认不发送上下文到网络。
- 日志必须脱敏。
- UI 要让用户知道某个推荐为什么出现。

## 8. 测试矩阵

每次改 IME 状态机，都至少测这些场景。

应用矩阵：

- TextEdit。
- Safari 或 Chrome 输入框。
- Warp terminal。
- 一个 Electron 应用。
- password/login/Secure Input 场景；如果无法进入登录界面，至少覆盖一个密码框和一个能触发 Secure Event Input 的场景。

行为矩阵：

- 普通英文输入。
- 拼音输入并空格上屏。
- 不完整拼音，如 `cesh`。
- 首字母输入，如 `wm`。
- Prompt trigger，如 `review`、`revie`。
- Backspace 连续删除。
- Esc 取消。
- Enter 原文提交。
- Space 默认候选提交。
- 数字键选候选。
- 翻页。
- 输入中途移动光标并编辑。

安装矩阵：

- 全新安装。
- 覆盖安装。
- 卸载后重装。
- 安装后输入法设置里可见。
- 输入法菜单里可切换。
- 配置和 Rime user data 不丢。

## 9. 给接手工程师的具体起步建议

第一天不要先做 AI。先做一个最小但完整的 IME 状态机修复。

建议第一组任务：

1. 读 `docs/macos-ime-pitfalls.md`。
2. 读 `InputController.swift`，画出现有按键入口。
3. 把 composition mutation 收敛到一个小模块或一组私有方法。
4. 彻底修 Backspace。
5. 加 composition cursor。
6. 调整 `Left/Right` 与翻页策略，并把它做成 setting。
7. 打 dev pkg，按测试矩阵手测。
8. 更新 `specs/001-macos-template-ime/VALIDATION.md` 和相关 docs。

并行补一个诊断切片：先只做隐私安全的 route/state 证据和设置窗口 smoke checklist，不做录屏、全文日志、AI 上下文采集。这个切片的价值是把 Backspace、Esc、Enter、Space、plain/modified arrows 的宿主差异变成可审计证据。

第二组任务再做配置面板和 Rime 设置。第三组任务做用户词库和学习。第四组任务才开始 Prompt 编辑器和 BYOK。

判断一项工作是否完成，不看代码是否能编译，而看用户能不能把它当正常输入法使用 30 分钟，不被候选消失、误提交、无法回删、登录卡住这类问题打断。
