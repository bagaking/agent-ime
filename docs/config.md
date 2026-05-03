# Template Configuration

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
      "title": "Review",
      "trigger": "review",
      "aliases": ["rev"],
      "description": "Run a structured parallel review.",
      "tags": ["review"],
      "body": [
        { "kind": "text", "value": "Run a quiet parallel review.\n" },
        { "kind": "text", "value": "Submit the result according to the configured rule." }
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
