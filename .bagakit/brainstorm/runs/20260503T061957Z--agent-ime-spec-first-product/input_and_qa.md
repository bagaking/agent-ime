# Input and QA: agent-ime-spec-first-product

- Status: in_progress
- Clarification status: complete

## Goal Snapshot
- Build a spec-first workflow for `agent-ime`, a Rust learning/product project.
- The spec set should let agents execute implementation reproducibly while humans learn from the same artifacts.
- The workflow should be: initial structure -> discuss concrete design with user -> converge -> deliver implementation-ready specs -> later execute to a shippable product.

## Source Markdown
- User request on 2026-05-03:
  - "我直接创建了新项目了, 直接去那里面搞吧"
  - "现在逻辑有点问题, 我们要的不是教人一步一步执行的教程, 而是按顺序推进就能得到成品的一组 spec 文件"
  - "$bagakit-brainstorm 初步结构以后, 就应该和我讨论看看具体怎么设计, 最终交付上线了"
- Current project root:
  - `/Users/bytedance/proj/priv/bagaking/agent-ime`
- Existing project state:
  - empty Git repo plus this brainstorm run
  - no Rust code yet
  - no finalized specs yet

## Scope and Success Criteria
- Scope:
  - design the spec system and first product slice for `agent-ime`
  - capture design options, tradeoffs, and user decisions
  - produce an implementation-ready handoff after discussion and review
  - proceed into implementation after decisions are sufficient
- Success criteria:
  - specs are not a step-by-step tutorial
  - tasks are ordered so sequential execution can produce a working product
  - every task has acceptance checks
  - Rust learning objectives are embedded as concept mapping, not classroom prose
  - user reviews the concrete design before final handoff
- Out of scope:
  - implementing Rust code before the brainstorm handoff is approved
  - treating initial structure as final design
  - starting with platform-native OS IME APIs before core product scope is settled

## Assumptions and Constraints
- Assumptions:
  - `agent-ime` should start as a small standalone Rust product, not as changes inside the Warp repository.
  - The final target is a complete macOS input method, not merely a CLI simulation.
  - Specs should be versioned in the repo and usable by future coding agents without chat history.
- Constraints:
  - The user wants an iterative design conversation before final delivery.
  - The artifact must support both agent execution and human learning.
  - Major choices must be discussed and recorded, not silently decided.

## Questioning Strategy

- Clarification gate:
  - ask only when the answer changes the plan, recommendation, constraint set, or handoff
  - if the agent can resolve it by research, do that instead of asking the user
- First ask core framing questions:
  - objective
  - success bar
  - hard constraints
- Then ask dependency-unlocking questions:
  - questions whose answers change multiple downstream choices
- Then ask detail-expansion questions:
  - preferences, examples, implementation taste, optional nice-to-haves
- Finally ask confirmation questions:
  - delivery format
  - review mode
  - final prioritization
- Ordering rule:
  - ask the highest-dependency, highest-branching questions first
  - avoid style or formatting questions before direction-setting questions
- Questions the agent should self-resolve instead of asking:
  - current public spec-driven development vocabulary and common file structure
  - obvious Rust project scaffolding conventions
  - generic definitions of IME, command routing, and validation language

## Question Cards

---

[[Brainstorm]]

- **Q-001**: 第一版“可上线成品”到底要上线到哪里？可以考虑：CLI 工具 / 桌面小应用 / macOS 输入法 / 先 CLI 后桌面再 IME。

  > 问这个是因为：交付目标会决定 spec 的边界、测试方式、依赖选择和任务切片。
  > 得到答案后：可以确定 first release 的产品形态和上线验收标准。

---

[[Brainstorm]]

- **Q-002**: “带有 subcommand 和语音输入的输入法”里，哪个是第一优先级能力？可以考虑：命令系统优先 / 语音输入优先 / 候选词与 composition 优先 / 三者都要但分阶段。

  > 问这个是因为：不同优先级会决定核心 engine 的数据模型先围绕 command、voice source 还是 IME composition 设计。
  > 得到答案后：可以设计最小领域模型，避免 spec 同时拉三条主线。

---

[[Brainstorm]]

- **Q-003**: 这个项目的学习目标更偏“Rust 基础训练”还是“Agent 可复现工程流程”？可以考虑：Rust 学习 70% / 工程交付 70% / 两者均衡但以成品为准。

  > 问这个是因为：同一组 specs 可以写成教学友好，也可以写成纯工程执行；比例不同会影响 LEARNING 文件的深度和任务粒度。
  > 得到答案后：可以确定每个任务里学习注释、验收、解释材料的密度。

---

[[Brainstorm]]

- **Q-004**: 你希望最终交付物是什么形式？可以考虑：只交付 specs / specs + Rust MVP / specs + 可运行 release 包 / specs + 后续 flow-runner 可执行队列。

  > 问这个是因为：brainstorm 的 handoff 终点必须明确，否则“交付上线”会含糊。
  > 得到答案后：可以确定 outcome_and_handoff 的目标路径和验收门禁。

---

[[Brainstorm]]

- **Q-005**: 初步结构之后的讨论节奏你希望怎样？可以考虑：我先给 2-3 个架构选项你拍板 / 每个关键问题逐个讨论 / 直接推荐一个主方案并列 fallback。

  > 问这个是因为：brainstorm 的价值在于收敛，而不是堆文档；讨论模式会决定下一轮输出形态。
  > 得到答案后：可以进入 finding_and_analyze，生成方案矩阵和专家评审材料。

---

## No-Question Path

- Use only when no clarification question is needed.
- No clarification questions needed because:

## Clarification Coverage (High-Impact Dimensions)
| Dimension | Status (`answered`/`deferred`/`not_needed`) | Evidence |
|-----------|---------------------------------------------|----------|
| Audience and primary reader intent | pending | |
| Success/acceptance criteria | pending | |
| Scope boundaries (in/out) | pending | |
| Constraints/resources/timeline | pending | |
| Deliverable form and review preference | pending | |
| Audience and primary reader intent | answered | User wants direct implementation; learning happens by reading clear commits. |
| Success/acceptance criteria | answered | Stable, reliable, elegant macOS release package. |
| Scope boundaries (in/out) | answered | In: full macOS IME, cross-application subcommand templates, intelligent candidates, composable template submit. Out for now: voice input. |
| Constraints/resources/timeline | answered | Use user's answers from 2026-05-03; no additional high-impact blocker identified before first implementation slice. |
| Deliverable form and review preference | answered | Agent should decide whether more questions are needed, then implement; commit messages should be clear as learning path. |

## Clarification Loop
- Missing details scan:
- Questions asked to user: see `Question Cards`
- User answers captured: see `raw_discussion_log.md`
- Remaining ambiguity (if any): exact UI polish, signing identity, and release distribution account are deferred until packaging phase; they do not block core architecture or first build.
- Exit rule:
  - Only set `Clarification status: complete` when high-impact unknowns are answered by user or explicitly deferred with rationale.

## Quality Review Prompt (Agent/Human)
- Review focus: question quality and decision readiness (qualitative, non-script gate).
- Suggested checklist:
  - Questions are concrete, user-answerable, and decision-relevant.
  - Coverage spans audience / success criteria / scope / constraints / review preference.
  - Remaining ambiguities are explicit with rationale.

## Intake Decisions
| Decision | Rationale |
|----------|-----------|
| Use `bagakit-brainstorm` before final specs | User explicitly requested brainstorm and discussion after initial structure. |
| Stop direct implementation/spec expansion until clarification | The user rejected tutorial-like direct progression and asked for design discussion before final delivery. |
| Target full macOS IME | User answered Q-001: "就是完整的 macOS输入法". |
| Defer voice input | User answered Q-002: "先不考虑语音好了". |
| Core product is cross-app subcommand templates and smart candidates | User described typing `review` or `revie` should offer prompts configured for review. |
| Learning is commit-driven | User answered Q-003: "直接实现吧...学习的部分直接看提交". |
| Final delivery is stable release package | User answered Q-004: "稳定可靠优雅的 release 包". |

## Completion Gate
- [ ] Scope and success criteria are explicit.
- [ ] Each user-facing clarification question uses the question-card template or `No-Question Path` explains why none were needed.
- [ ] Critical unknowns are tracked with owner/date.
- [ ] Question cards stay low-noise and readable; detailed normalization lives in `raw_discussion_log.md`.
- [ ] Clarification coverage table is closed (`answered/deferred/not_needed` with evidence).
- [ ] Clarification loop completed (`Clarification status: complete`).
- [ ] Stage status updated before moving to analysis.
