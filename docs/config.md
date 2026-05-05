# Configuration

AgentIME loads user templates from:

```text
~/Library/Application Support/AgentIME/templates.json
```

If that file does not exist, the app falls back to the bundled `templates.json`.

## Shape

```json
{
  "templates": [
    {
      "id": "review",
      "title": "中文评审",
      "trigger": "评审",
      "aliases": ["pingshen", "ps", "review-zh"],
      "description": "生成结构化中文评审指令。",
      "tags": ["review", "zh"],
      "body": [
        { "kind": "text", "value": "请进行一次结构化中文评审。\n" },
        { "kind": "text", "value": "重点关注正确性、架构合理性、鲁棒性、复杂度、自解释性、工艺感和清晰程度。" }
      ]
    }
  ]
}
```

`body` may also be a plain string:

```json
{
  "body": "Rewrite this text clearly while preserving the original intent."
}
```

## Required Fields

- `id`: stable unique template id
- `title`: candidate title
- `trigger`: main typed command
- `body`: committed text or ordered text parts

Optional fields:

- `aliases`
- `description`
- `tags`

Triggers and aliases are UTF-8 strings. A Chinese command can use a Chinese
trigger such as `评审` and pinyin aliases such as `pingshen` or `ps`.

## Usage Cache

AgentIME records committed template ids in:

```text
~/Library/Application Support/AgentIME/usage.json
```

The cache stores only:

- `template_id`
- use count
- last-used Unix timestamp

It does not store typed input text, committed template body text, selected app
content, or host application context. The Rust core uses this cache only as a
small ranking boost among matching candidates.

## Validation Rules

The Rust core rejects:

- duplicate template ids
- blank `id`, `title`, `trigger`, or alias
- surrounding whitespace in required fields
- duplicate aliases within one template
- empty body
- NUL bytes in required fields, body, description, or tags

## Test A Config

```bash
cargo test -p agent_ime_core
```

For manual testing, edit:

```text
~/Library/Application Support/AgentIME/templates.json
```

Then reinstall or restart AgentIME so the host reloads the file.

## Input Settings

Candidate UI and trust-sensitive behavior are loaded from:

```text
~/Library/Application Support/AgentIME/settings.json
```

If that file does not exist, the app falls back to the bundled
`settings.json`.

```json
{
  "visible_candidate_limit": 9,
  "candidate_layout_density": "compact",
  "left_right_paging_enabled": false,
  "prompt_candidates_enabled": true,
  "usage_history_enabled": true
}
```

- `visible_candidate_limit`: how many numbered candidates to show per page.
  Values are clamped to `1...9` because number-row selection only has keys
  `1...9`.
- `candidate_layout_density`: `compact` or `comfortable`.
- `left_right_paging_enabled`: compatibility switch for candidate paging
  shortcuts. When enabled, left and right arrows page candidates while composing,
  and `[`/`]` plus `-`/`=` also page candidates. The default is disabled so
  left and right arrows move the panel-owned composition cursor; PageUp/PageDown
  still page candidates.
  Existing user `settings.json` files keep their stored value until the user
  changes this setting, deletes the file, or saves new settings from the menu.
- `prompt_candidates_enabled`: when disabled, configured prompt templates are
  hidden and AgentIME behaves like normal text/Rime input.
- `usage_history_enabled`: when disabled, AgentIME does not read `usage.json`
  for ranking and does not record committed template ids.

Malformed user settings are logged and ignored so a broken settings file does
not disable the input method. Missing fields keep their default values.
