# DeepSeek Harness (DSH)

The Agency ships **1402 expert instruction skills** for [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) (`dsh`).

## What this is (and is not)

DSH skills are *reusable instruction bundles* the `skill` tool injects into the
current conversation. They are **not** isolated subagents: there is no parallel
execution, model routing, or per-skill tool allow-list. In DSH terms these are
"专家指令技能库", not a subagent ecosystem — so NEXUS phase orchestration and the
`_solution/*` meta-agents do **not** gain delegation powers here.

## Install

```bash
./scripts/convert.sh --tool dsh          # generate integrations/dsh/
./scripts/install.sh --tool dsh          # copy to ~/.dsh/skills/ (or $DSH_HOME/skills)
```

Skills land in `~/.dsh/skills/agency-<id>/SKILL.md`, or under
`$DSH_HOME/skills` when `DSH_HOME` is set (empty/whitespace counts as unset — DSH
reads only `DSH_HOME`; no other root variable is honored).

## Invoke

- **Core divisions** (engineering, design, product, data-science, cybersecurity,
  project-management, quality, testing — 297 agents) stay model-invocable: they
  appear in the per-session catalog and the model can select them by description.
- **Everything else** (1105 agents) is rendered with `disable-model-invocation: true`
  and is reachable only by typing `/agency-<id>` — e.g.
  `/agency-engineering-frontend-developer`.

## Automated verification

Deterministic checks (no model required) — point DSH's own skill provider at an
installed tree and confirm it reports every skill as valid:

- 1402 discovered candidates, 1402 distinct `name`s, `complete: true`
- 297 model-invocable (core divisions), 1402 user-invocable
- 0 illegal kebab names and 0 `ignored: invalid skill name` warnings
- loading a core and a long-tail skill returns a non-empty body whose `name`
  matches its directory

Live model checks:

- `dsh headless` **ignores credentials saved by the GUI** and needs
  `DEEPSEEK_API_KEY` from the launch environment, `<cwd>/.env`, or
  `$DSH_HOME/.env`. To reuse a GUI sign-in instead, drive the `sdk` profile over
  stdio JSON-RPC and initialize with `provider: "deepseek-account"`,
  `model: "deepseek-flash"` (web/sdk keep saved credentials first).
- Expected behavior: the first request carries a 297-entry catalog; a
  domain-specific task makes the model call `skill` with an `agency-*` name; a
  leading `/agency-<id>` (including long-tail skills absent from the catalog)
  produces a `skill-invocation` user message containing `<skill_content>` and
  makes no `skill` tool call.
- Git Bash on Windows rewrites a leading `/agency-...` argument or environment
  value into `C:/Program Files/Git/...`. Read the prompt from a file or set
  `MSYS_NO_PATHCONV=1` when scripting the check.

## Known limitations

- **Catalog cost**: model-invocable skills are injected as a persistent user-role
  catalog each session. The 297 core skills are ≈12–17k tokens; exposing all 1402
  would be ≈57–82k tokens. Install a `--division` subset if you want a smaller catalog.
- **Body truncation under pressure**: once loaded, a `skill` result over 8192
  characters may be trimmed to head 4096 + tail 1024 when compaction triggers
  (≈95% of SKILL.md files exceed this). Put critical instructions near the top.
- **Routing quality**: the catalog shows only `name` + `description`; Chinese or
  near-duplicate descriptions can cause mis-selection. Refining descriptions is a
  separate content task.
- **Uninstall is conservative**: removing a skill deletes only its `SKILL.md` and
  then `rmdir`s the directory if empty. Files you add to a skill directory (e.g.
  `references/`) are kept.
- **Preview API**: DSH is a developer preview with declared breaking changes. This
  integration targets the current `master` skill contract.
- **Project scope not supported**: only user-level `~/.dsh/skills` is written.
  DSH also reads `<git-root>/.dsh/skills` (rank 100) and `<git-root>/.agents/skills`;
  place files there manually if you need project-scoped skills.
- **DSH config precedence**: DSH resolves its home as "explicit config >
  `$DSH_HOME` > `~/.dsh`". If you point DSH at a custom config path, set
  `DSH_HOME` to match, or skills installed here may not be discovered.
- **No prompt-injection scan**: agent bodies are treated as trusted local content
  and injected verbatim by DSH; this integration does not add a scan gate.
