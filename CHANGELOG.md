# Changelog

## [2.3.0](https://github.com/z451047442-debug/agency-agents/compare/v2.2.6...v2.3.0) (2026-12-13)


### Added

* **dsh:** Bash 安装器支持 DSH（含语义 verify 与安全卸载） ([284360c](https://github.com/z451047442-debug/agency-agents/commit/284360cd62c56d6ac6f870fc95e0a6b558068e1d))
* **dsh:** convert.py 新增 DSH skill 转换器与分层 ([a7ef0ac](https://github.com/z451047442-debug/agency-agents/commit/a7ef0ac70d70673edb93eb917f915c85d8e7229a))
* **dsh:** install.py 支持 DSH 语义校验与安全卸载 ([60d29a1](https://github.com/z451047442-debug/agency-agents/commit/60d29a1a6ef2b6e0027848203f1d87790b415859))
* **dsh:** 文档、构建与 check-tools 渲染器断言 ([9f5fadf](https://github.com/z451047442-debug/agency-agents/commit/9f5fadff9dd14742bfe4f59ce9386dc3f2333033))
* **dsh:** 注册 DSH 工具契约与共享 slug 规范化 ([cc654b5](https://github.com/z451047442-debug/agency-agents/commit/cc654b5e1f51d0650cc94ed0a9ce576270713014))


### Fixed

* **dsh:** 修复 Bash 根目录派生与 ARCHITECTURE 再生成 ([70d35ff](https://github.com/z451047442-debug/agency-agents/commit/70d35ff959b279619c98e2ec63a8f65f6b92a6a8))
* **dsh:** 补不变量/路径回归测试并修子集 verify 假阴性 ([c3f0cc4](https://github.com/z451047442-debug/agency-agents/commit/c3f0cc434446c272ef02e7d2ae7187263335c246))


### Changed

* DSH Skills 集成（7 提交） ([83a57df](https://github.com/z451047442-debug/agency-agents/commit/83a57df17a52103875cfedd6c8d7487ce5607b77))
* fail closed when schema validation is unavailable ([e2b4d46](https://github.com/z451047442-debug/agency-agents/commit/e2b4d469efe7049c6995fd74e5c3e38d7c70ab89))
* harden installers, validation gates, and generated docs ([d30d901](https://github.com/z451047442-debug/agency-agents/commit/d30d901b35969f62e155194a14f6755e197def2a))


### Documentation

* **dsh:** 补充自动化验证与 headless 凭据说明 ([449a424](https://github.com/z451047442-debug/agency-agents/commit/449a42493c8eea06b3eedb8aee6436ca79db2d6c))

## [2.2.6] — 2026-10-29 — Windows Incremental Conversion Fix

### Fixed
- 修复 Windows 粗粒度 mtime 下 incremental conversion 误判输出过期、重复转换的问题；测试显式覆盖“mtime 相等视为新鲜”和“源文件更新后重写”两种场景。

## [2.2.5] — 2026-10-28 — Content Dedup, Gate Repair & Baseline Recalibration

### Changed
- 清理 420 处 `trimmed for brevity` 标记；修复 141 个 agent 文件中的 151 处拼接 Markdown 标题；补齐 64 个缺失章节；将高频重复段落替换为按 agent 唯一的文本。
- 27 个 safeguards/output_spec 门禁失败 agent 补充交付物格式表、免责声明/升级路径与协作边界；D 级从 29 个降至 **0**，全部 agent ≥8。
- 评分基线经明确确认后从 A+B 88.3% / D 46 更新为 A+B **70.2%** / D **0**（mean 11.84，median 11.0）；这是去重后的新基线。

### Fixed
- 修复 Bandit B613 High：将 `scripts/lint-agents.py` 中不可见 Unicode 检测键改为 `\uXXXX` 转义；Medium/High 均为 0。
- 恢复 7 个 agent 缺失的 Deliverable / Success Metrics / Workflow 章节；lint warning 7 → **0**。
- 规范 13 个文件 EOF 为单个换行；`git diff --check` 通过。

### Validation
- 测试：**1453 passed, 18 skipped**；覆盖率 **90.11%**。
- Lint：1402 文件，**0 errors / 0 warnings / 0 short**。
- Ruff、mypy、audit-security、bandit（0 Medium/High）、validate-index、check-dupes、architecture/browser/index/shard、divisions/tools/i18n 全部通过。
- `convert.py --check`：integrations 与源文件同步（1402 agents；18,226 conversions）。
- 已知非阻塞项：8 个 agent 无 reference 信号；48 处截断代码块解析告警。

## [2.2.4] — 2026-09-07 — Bug Fixes & Production Readiness

### Fixed
- **High**: `contribute.py` `estimate_effort` 用 `structure < 3`（v1 structure 实为 0-1，恒真）导致 `easy` 分支死代码、贡献面板 beginner 过滤失效 — 改为 `< 1`
- **High**: `convert.py --check` 经硬编码 `_OMC_OUT` 副作用重写真实 `integrations/oh-my-claudecode/`，且 OMC 被排除在 diff 外从未被校验 — `--check` 跳过 OMC 生成，消除副作用
- **High**: `telemetry.py` 推荐逻辑用 `<7`、`/10`（score --json 现为 v7 0-18）导致推荐几乎不触发且打印错值 — 改按 grade 判定并打印 `/18`
- **High**: `score-agents.py --compare` NEW agent 把自身 total 计入 net 求和；base 评分 temp 文件父目录名导致 risk_tier 恒为 general — temp 文件写入 `<category>/` 子目录、net 排除 NEW
- **Medium**: `build-architecture.py get_coverage_threshold` 搜 `cov-fail-under`（pyproject 实为 `fail_under`）恒返回硬编码 90 — 改搜 `fail_under`
- **Medium**: `expand-agent.py` 诊断量纲过时（Depth/3、Structure/3、FM/2、Health/2）且 `file_health < 2` 恒真 — 更正为真实量纲、改 `< 1`
- **Medium**: `scoring/report.py` `print_json_report` 对空 results 除零 — 加保护
- **Medium**: `install.py` 多文件工具（kimi/openclaw）的 `system.md`/`AGENTS.md`/`IDENTITY.md` 装到字面量 `{slug}` 目录；全量卸载只删 `.md` — `resolve_dest` 正确保留路径中 `{slug}`、卸载同时删目录
- **Medium**: `clean.py` 漏 codex/osaurus/hermes/oh-my-claudecode/by-category 目标且 gemini-cli 路径写错 — 补全并更正
- **Low**: `shard-index.py` `_index.json` size_kb 漏 wrapper 字段 — 用实际字节数；`feedback.py purge` 只删 FEEDBACK 不删 USAGE — 两者都删；`check-contributor-ladder.py` 漏 `Co-Authored-By:` trailer — 兼容；`batch-nexus-roles.py` 结尾 `---` 无换行粘接 — 补 `\n`；`scoring/engine.py _SHIMS` 补类型注解（mypy）；`quality.py`/`agent-lifecycle.py` 注释量纲更正

### Data
- **AGENTS.json**: 重新生成（1402 agents / 62 categories，修正 finance-securities-trader 的 depends_on 旧引用）
- **lottery/lottery-customer-service.md**: 删除重复样板、补 4 跨类目 depends_on 与 Edge Cases/Collaboration 内容（评分 7.25 D → 12.2 B）
- **ARCHITECTURE.md/html**: 重新生成（版本同步至 v2.2.3、测试数 1437）

### Verification
- pytest: 1417 passed / 0 failed / 20 skipped，覆盖率 92.40%（门禁 ≥90%）
- lint: 0 错误 / 9 警告（均为 >55KB 建议拆分的内容级 WARN）
- mypy: no issues in 68 files
- score gate: `--threshold 8` 通过；depends_on 6840 引用 0 损坏；generate-index/validate-index/build-architecture --check 全过

## [2.2.3] — 2026-08-14 — AI Review & Production Readiness

### Fixed
- **Critical**: `tests/test_rebalance_nexus_phases.py` apply 测试未隔离 REPO，运行测试会真实改写 1400 个 agent 文件 — 已隔离并补真实断言
- **Critical**: `_shared.atomic_write` 默认 `newline=None` 在 Windows 写 CRLF，与 `.gitattributes eol=lf` 及 lint CRLF-ERROR 规则系统性冲突 — 默认改为 LF，全部生成物重新生成
- **Critical**: `build-architecture.py --check` 渲染含分钟级时间戳，重渲染比对恒失败 — 复用已提交时间戳
- **Critical**: ci.yml 数量断言 1400 vs AGENTS.json 1402 必红 — pyproject 描述更新为 1402，断言升级为磁盘/索引/pyproject 三方比对
- **Critical**: `batch-add-deps.py` 插入点算法可能把 depends_on 插入块标量内部损坏 frontmatter YAML — 改为安全锚点
- **Critical**: `tests/test_convert.py` TestMain 未隔离模块级 OUT 常量，测试会真实清理重建 integrations/ — 补 patch `OUT`/`_OMC_OUT`
- **High**: `score-agents.py` 基线统计在过滤后用过滤数量做分母（a_pct 可超 100%）；`--compare` 用旧 0-10 引擎却显示 /18；FLOOR 报错 /10 — 全量分母、统一 v7 引擎、/18
- **High**: `scoring/report.py` v7 模式 Perimeter 统计读 v1 字段（thin 恒全量、stale/broken 恒 0）— 按字段存在性统计；JSON 报告增加 v7 门禁字段
- **High**: `search-agents.py` `--regex` 非法正则直接 traceback — CLI 边界预编译校验；场景映射清理 3 个已删类别
- **High**: `convert.py --check` 浅比较漏检嵌套新增/删除文件 — 完整递归快照对比（README 按 basename 排除）
- **High**: `install.py` 非 identity 格式用子串匹配可能装错文件；list/verify/uninstall 只认 .md — 精确匹配并支持全部格式
- **High**: 9 个 agent 文件含未填充模板占位符、14 处占位链接、8 处坏 depends_on、1 处乱码、8 个重复 emoji 键、2 个错域/结构损坏文件 — 全部修复
- **Medium**: 558 个文件 Identity 区模板碎片清理；评分阈值文档六种口径统一（SCORING/TIERS/MAINTAINERS/CLAUDE.md 对齐 CI 实际）；README 家族数量口径 1402/63/15/100 场景；`integrations/by-category` 重新生成并删除 4 个过期分片；schema 增加 `tools`/`category` 可选属性；`.gitignore` 补 `integrations/oh-my-claudecode/`；GBK 控制台箭头乱码改 ASCII；`release-type: simple`→`python`；coverage omit 补 `_archive/` 与 `agency_cli.py`；`install-remote.py` 下载路径加固
- **Low**: 死代码清理（slugify/局部 score_agent/extract_agent_dirs 等）、删除无效 `--freshness` 参数、`check-contributor-ladder.py` 2025-01-01 时间炸弹改为动态首提交日期、恒真断言测试修复、CLAUDE.md 命令示例与 CLI 对齐

### Data
- **AGENTS.json**: 重新生成（1402 agents / 62 categories，LF）
- **integrations/**: 全部工具产物重新转换（18226 次），OMC 插件产物重建
- **ARCHITECTURE.md/html、agent-browser.html**: 重新生成（1402/62）
- **评分**: mean 10.8 → 11.01（`_TOOL_FRAMEWORK_RE` 补 IGNORECASE 后质量信号识别更全）

### Verification
- pytest: 1417 passed / 0 failed / 20 skipped，覆盖率 92.42%（门禁 ≥90%）
- lint: 0 错误 / 9 警告（均为 >55KB 建议拆分的内容级 WARN）
- depends_on: 6836 条引用 0 损坏；convert --check / build-architecture --check 全部通过

## [2.2.2] — 2026-08-02 — CI Recovery & Cross-File Consistency

### Fixed
- **Critical**: `ci.yml` hard assertion `total_agents == 1399` — CI permanently red (AGENTS.json is 1400). Synced `pyproject.toml`.
- **Critical**: `convert.py --check` always failed — OMC plugin not in `_CONVERT_EXTERNAL`.
- **Critical**: `extract-patterns.py` key mismatch (`agent_id` → `agent`) — all ratings classified as "unknown".
- **High**: `score-agents.py --compare` net change always 0 — `isinstance(delta, int)` always false for float deltas.
- **High**: `contribute.py` effort never "done" — v1 dimension caps changed without updating thresholds.
- **High**: `expand-agent.py` structure/frontmatter thresholds always true on v1 0-1 scales.
- **Medium**: `quality-report.py` incorrect per-dimension max scores.
- **Medium**: `install.py` silently skipped 4 tools (antigravity/osaurus/kimi/openclaw).
- **Medium**: `install-remote.py` --tool arg parsed but ignored; now rejects unsupported tools.
- **Medium**: `build-agent-browser.py` XSS — agent name/description/emoji unescaped in HTML.
- **Low**: `CONTRIBUTING.md` referenced deleted `requirements-dev.txt`.
- **Low**: `QUICKSTART.md` `--popular` flag doesn't exist → `--stats`.

### Data
- **AGENTS.json**: regenerated (1400/62); `_solution-reality-checker` emoji fixed.
- **.score-history.jsonl**: deduplicated.
- **CRLF → LF**: 16 files converted.

### Documentation
- **README/README-zh**: count 1399→1400, Python 3.9+→3.10+, removed hardcoded paths.
- **ARCHITECTURE.md/html**: regenerated with correct counts.
- **LICENSE**: copyright "AgentLand"→"The Agency", 2025→2026.
- **agent-submission.yml**: removed 4 deprecated categories, added 4 missing.

## [2.2.1] — 2026-07-31 — Bug Fixes & Data Consistency

### Fixed
- **Critical**: `fix-lint.py` undefined variable `ruff_output` — NameError crash on lint issue detection
- **High**: `batch-add-hardening-v2.py` duplicated fallback appending `nexus_roles` twice
- **High**: `quality-report.py` threshold mismatch with v1 scoring engine — `_estimate_fix_effort` always triggered suggestions
- **Medium**: `_shared/__init__.py` `atomic_write` caught `BaseException` instead of `Exception`
- **Medium**: `analyze-deps.py` in-place `.update()` mutation of module-level `CROSS_CATEGORY_BONUS` dict
- **Medium**: `extract-patterns.py` feedback file path/format inconsistent with `feedback.py`
- **Low**: Various ruff lint issues (unused imports, duplicate set items)

### Data
- **AGENTS.json**: regenerated — fixed 70 emoji values with literal double-quote characters; `total_categories` corrected 63→62
- **CLAUDE.md**: agent count 1399→1400 to match AGENTS.json actual

### Schema
- **agent-index.schema.json**: added missing `tags`, `keywords`, `model_tier`, `tdd_framework` properties
- **tools.schema.json**: added `omc-plugin` to format enum

### Changed
- `pyproject.toml`: version synchronized with `.release-please-manifest.json`
- `generate-index.py`: category count derived from agents list (more robust)
- `search-agents.py`: outdated error message now references `.py` instead of `.sh`

## [2.2.0] — 2026-07-29 — ECC Patterns: Security, Cost Awareness & Feedback Loop

### Added
- **Security**: `scripts/audit-security.py` — scans shell/Python/config files for dangerous patterns (curl pipe bash, hardcoded secrets, pickle, yaml.load, shell=True). Integrated into quality.py pipeline.
- **Cost Tier**: `model_tier` frontmatter field (premium/standard/economy) for cost-aware agent routing in NEXUS orchestrator
- **TDD Framework**: `tdd_framework` frontmatter field for language-specific test framework declarations (e.g. `pytest --cov`, `go test -cover`)
- **Fix-Lint**: `scripts/fix-lint.py` — incremental ruff + mypy auto-fix pipeline with --check/--apply modes
- **Feedback Loop**: `scripts/extract-patterns.py` — analyzes feedback.json to surface low-rated agents, common issues, and improvement suggestions
- **Architecture**: OMC Smart Plugin layer (5B) added to ARCHITECTURE.md/html with 4 artifact cards

### Changed
- `quality.py` pipeline now includes security audit step before ruff
- `build-architecture.py` includes new scripts in quality/maintenance/discovery categories
- Agent anatomy docs show new optional fields (model_tier, tdd_framework)

## [2.1.4] — 2026-07-29 — Bug Fixes & Documentation Accuracy

### Fixed
- **Bug**: `test_integration_pipeline.py` passed wrong argument type to `validate_depends_on()` — integration test was silently non-functional
- **Bug**: `analyze-deps.py` `find_cycles()` no exception handling on file read — runtime crash on unreadable agent files
- **Bug**: `score-agents.py` `--compare` displayed `X/10` but v7 scores are on 0-18 scale — misleading output
- **Bug**: `analyze-deps.py` reverse cross-category bonus overwrote hand-calibrated explicit values

### Documentation
- **README**: `project-management` agent count corrected from 22 to 24
- **README-zh**: All 56 category counts synchronized with AGENTS.json actual data; added 4 missing categories (gis, thinking-models, home-lifestyle, parenting-family); updated all 7 group header totals
- **ARCHITECTURE**: Integration targets updated from 6 to actual count; removed non-existent `convert_copilot` reference
- **CONTRIBUTING**: Fixed broken reference to non-existent `CONTRIBUTORS.md`

### Improved
- **Reliability**: `batch-nexus-roles.py` and `rebalance-nexus-phases.py` now use `atomic_write()` — prevents partial file corruption on crash
- **Robustness**: `nexus-orchestrator.py` gate mode now handles `EOFError` gracefully (piped stdin)
- **Robustness**: `ab-evaluate.py` now searches subdirectories for agent files (supports nested categories like game-development/)
- **Portability**: `check-agent-originality.sh`, `check-divisions.sh`, `analyze-deps.sh` now use python3→python fallback chain with version validation
- **Schema**: `agent-frontmatter.schema.json` added `lifecycle` field (managed by `agent-lifecycle.py`)
- **Config**: `release.yml` release-type aligned with `release-please-config.json` (`python` → `simple`)
- **Code**: `generate-index.py` uses `json.dumps()` for version/generated fields instead of raw string concatenation

## [2.1.3] — 2026-07-28 — Bug Fix & Code Quality

### Fixed
- **Bug**: `score_agent_v7()` missing `v7_word_count` field — all agent word counts showed 0 in scoring reports
- **Code**: `install-remote.py` removed unused `import sys`, fixed placeholder-less f-string
- **Reliability**: `install-remote.py` added `timeout=30` to both `urlopen()` calls (was no timeout)
- **Style**: `ab-test.py` PEP 8 import ordering (`from pathlib` moved to import block)

### Added
- **Tests**: `tests/test_install_remote.py` with 9 unit tests (slugify + install_agents with mocked network)
- **Config**: `pyproject.toml` coverage omit expanded to include `install.py` and `fix-filename-prefixes.py`

## [2.1.2] — 2026-07-26 — Data Consistency & Code Quality Hardening

### Fixed
- **Data**: `divisions.json` removed 4 zombie entries (hr-tech, network-engineering, securities, security) — 66→62 divisions, resolving check-divisions CI failure
- **CI**: `quality.sh` replaced stale `check-deps.sh` reference with `analyze-deps.py --validate`
- **CI**: `quality-gate.yml` corrected summary labels from v6 to v7 + removed redundant threshold step
- **Code**: `convert.py` unified `discover_agents()` to shared `_shared.discovery` implementation — `_solution` agents now included in conversions
- **Code**: `lint-agents.py` reused `git_last_modified()` from `_shared.validators` — eliminated duplicate subprocess logic
- **Docs**: Updated README example commands (`security` → `cybersecurity`); regenerated ARCHITECTURE.md

### Removed
- **Code**: Deleted v5/v6 scoring engines from `score-agents.py` (~570 lines of dead code) — only v7 remains active
- **Tests**: Deleted v5/v6 test classes from `test_score_agents.py` (~400 lines)

### Improved
- **Reliability**: Added `atomic_write()` utility (tmp+rename pattern) across `generate-index.py`, `agent-lifecycle.py`, `nexus-orchestrator.py`
- **Code**: Replaced 21 bare `except Exception` with specific exception types across 11 scripts
- **Tests**: Added missing `sys.path.insert` in `test_lint_agents.py`; updated convert/lifecycle/batch test mocks for refactored APIs
- **Docs**: Cleaned up stale `check-deps` references in `docs/SCRIPT-ARCHITECTURE.md` and `scripts/build-architecture.py`

## [2.1.1] — 2026-07-26 — Pipeline & Schema Hardening

### Fixed
- **CI/CD**: `nightly-full-audit.yml` replaced removed `scripts/check-deps.sh` with `analyze-deps.py --validate`
- **Schema**: `agent-index.schema.json` added `version`, `date_added`, `lifecycle`, `vibe` fields (was 1,399 validation errors)
- **Schema**: `tools.schema.json` aligned `format` enum, `dest` type, and `required` with actual `tools.json` data (was 42 errors)
- **Security**: `SECURITY_EXEMPT_AGENTS` expanded from 4 to 12 agents to reduce false-positive warnings
- **Code**: 4 batch scripts now use atomic tmp→replace writes to prevent file corruption
- **Code**: `batch-date-added.py` added missing `newline="\n"` to prevent CRLF on Windows
- **Code**: 4 `except Exception: pass` blocks replaced with specific exception types
- **Docs**: Removed 4 stale category references from `CONTRIBUTING.md`
- **Docs**: `CONTRIBUTING_zh-CN.md` synced categories + added Getting Started, Contribution Tiers, PR Scope, Tool Compatibility
- **Docs**: Updated agent/category counts across 4 files

## [2.1.0] — 2026-07-26 — Multi-Expert Audit & Architecture Refinement

### Changed
- **Scoring**: Unified to v7 engine (0-18 scale) with calibrated thresholds; removed v3/v5/v6
- **Categories**: Merged security→cybersecurity, hr-tech→hr, securities→finance, network-engineering→infrastructure (66→62)
- **Agent count**: 1,406→1,399 due to deduplication of 7 overlapping security agents

### Fixed
- **AGENTS.json**: ~2,200 quote-format inconsistencies resolved via `get_field()` YAML quote stripping
- **README-zh.md**: 4 data inconsistencies fixed (domains, tools, agent counts, acknowledgments)
- **CLAUDE.md**: File size threshold corrected (10 KB→55 KB); check-deps references updated
- **install/lib.sh**: ALL_DIVISIONS expanded from 16 to 61 categories

### Removed
- `scripts/check-deps.py` / `check-deps.sh` — thin wrappers, superseded by `analyze-deps.py --validate`
- `security/` directory — 8 agents migrated to `cybersecurity/`

### Added
- 7 previously undocumented scripts now documented in CLAUDE.md (ab-test, validate-index, shard-index, etc.)

## [2.0.4] — 2026-07-25 — Bug Fixes & Quality Hardening

### Fixed
- **High**: `scripts/_shared/validators.py` — `find_broken_links()` now skips external `http(s)://` URLs, preventing false-positive broken link reports
- **High**: `scripts/score-agents.py` — `relative_to(REPO)` wrapped in try/except to handle file paths outside the repo (fixes pre-commit hook quality gate crash)
- **Medium**: `scripts/build-architecture.py` — fallback test count changed from sentinel `-1` to `0` for clean output rendering
- **Medium**: `scripts/convert.py` — `gold` color corrected from duplicate `#EAB308` to `#FFD700`; docstring fixed from "21" to "20" CSS colour names

### Cleaned
- Removed 28 one-off batch processing scripts and data artifacts (`upgrade_b_to_a*.py`, `fixup-*.py`, `batch-*.py`, `quality-dashboard.html`, `scores-data.json`, etc.)
- `pyproject.toml` — removed stale coverage omit and ruff per-file-ignores entries for deleted scripts

### Improved
- Test coverage threshold raised from 80% to 90%
- Added 40+ new tests covering `--cross-stats`, `--cycles`, `scenario_search`, `record_usage`, `prompt_for_feedback`, and `phase_distribution` CLI paths
- `scripts/telemetry.py` excluded from coverage (opt-in utility)
- Pre-commit hook hardened: `MAINTAINERS.md` and `QUICKSTART.md` excluded from agent scan; temp files now created inside repo for scorer compatibility

## [2.0.3] — 2026-07-25 — Consistency & Quality Baseline

### Fixed
- **High**: `CLAUDE.md` — agent count corrected 1200+→1406, categories 50+→66
- **High**: `ARCHITECTURE.md` — version aligned (2.0.1→2.0.2), NEXUS phases 8→7, coverage threshold field fixed, integration targets 6→14 with full tool table
- **High**: `scripts/_shared/validators.py` — removed non-existent `medical-devices` from HIGH_RISK_CATEGORIES (caused incorrect risk tiering)
- **High**: `pyproject.toml` — fixed `add_methodology_framework*` omit glob (underscore→hyphen), added 3 missing historical scripts to omit list
- **Medium**: `scripts/build-architecture.py` — fixed E402 (import not at top of file)
- **Medium**: `scripts/nexus-orchestrator.py` — fixed E402 (import not at top of file)
- **Medium**: `scripts/telemetry.py` — fixed E402 (import not at top of file)
- **Medium**: `scripts/feedback.py` — fixed E402 (import not at top of file)

### Changed
- **Low**: `pyproject.toml` — added per-file-ignores for legacy maintenance scripts to suppress known ruff warnings
- **Low**: `scripts/quality.py` — added comment explaining `--cov-fail-under=35` vs CI 80% threshold

## [2.0.2] — 2026-07-24 — Code Quality & Documentation Audit

### Fixed
- **Critical**: `scripts/score-agents.py` — fixed banker's rounding in health_score (`round(0.5)=0` → `int(x+0.5)`)
- **Critical**: `scripts/score-agents.py` — Top 10/Bottom 10 now sort by version-correct score field (v5/v6/v7)
- **Critical**: `scripts/score-agents.py` — Bottom 10 display uses version-specific risk_tier field
- **Critical**: `scripts/lint-agents.py` — handles `UnicodeDecodeError` gracefully instead of crashing
- **Critical**: `scripts/install.sh` — parallel mode passes multi-word arguments via positional `$1`
- **High**: `schemas/agent-frontmatter.schema.json` — added `slate` to color pattern
- **High**: `divisions.json` — fixed label casing: Hr→HR, Hr Tech→HR Tech, Iot→IoT
- **High**: `pyproject.toml` — added `bandit>=1.7` to dev dependencies
- **High**: `requirements.txt` — converted from lock-file to declarative dependency format
- **High**: `README.md` / `README-zh.md` — agent count 1,366→1,406, categories 65→66, tools 26→14
- **High**: `ARCHITECTURE.md` — fixed Phase 2 duplication, 8→7 phases, test count unified, version updated
- **High**: `docs/DEVELOPMENT.md` — Python version aligned with pyproject.toml (3.11+→3.10+)
- **High**: `docs/TIERS.md` — updated generation metadata to v7 engine

### Removed
- 19 root-level junk files: development scripts, empty files, leftover artifacts
- 3 `_solution/` .csproj files (staged for deletion)

## [2.0.1] — 2026-07-24 — Production Readiness Audit

### Fixed
- **Critical**: `pyproject.toml` — moved `--cov-fail-under=80` from global pytest addopts to `[tool.coverage.report]` (fixes cross-platform CI crashes without pytest-cov)
- **Critical**: `scripts/check-deps.py` — added `if __name__ == "__main__"` guard to prevent import-triggered subprocess execution
- **Critical**: `scripts/_shared/frontmatter.py` — `get_field()` now parses multi-line YAML block scalars (`|`, `>`)
- **Critical**: `scripts/_shared/validators.py` — `git_last_modified()` handles `ValueError`; `find_broken_links()` strips URI fragments before path check
- **Critical**: `scripts/lint-agents.py` — broken link detection strips URI fragments (e.g., `file.md#section`)
- **Critical**: `.release-please-manifest.json` / `release-please-config.json` — version aligned with `pyproject.toml` (2.0.0)
- **High**: `scripts/score-agents.py` — `--v5`/`--v6`/`--v7` flags now show correct version scores in terminal output
- **High**: `scripts/convert.py` — `run_hermes()` catches `CalledProcessError` + `FileNotFoundError` without aborting pipeline
- **High**: `CLAUDE.md` — fixed reference to non-existent `scripts/check-tools.py`
- **High**: `schemas/tools.schema.json` — added `kebab` to required fields, matching `check-tools.sh` validator
- **High**: `schemas/agent-frontmatter.schema.json` — fixed `$id` URI format consistency
- **High**: `scripts/batch-add-deps.py` — aligned hardcoded exclude list with `_shared/discovery.py` EXCLUDE_DIRS
- **High**: `.github/workflows/quality-gate.yml` — fixed threshold/comment mismatch (v6 >=10)
- **High**: `.github/workflows/ci.yml` — raised score-gate threshold from 6 to 9 (v5 scale 0-15)
- **Medium**: `README.md` / `README-zh.md` — agent count updated 1,292 -> 1,406
- **Medium**: `ARCHITECTURE.md` — test count updated 1,153 -> 1,161
- **Medium**: `.github/workflows/check-divisions.yml` — added Python setup step
- **Medium**: `.gitignore` — added `.mypy_cache/` and `.ruff_cache/` entries
- **Low**: `scripts/git-hooks/pre-commit` — cross-platform Python detection + temp file paths
- **Tests**: `tests/test_check_deps.py` — adapted to call `mod.main()` after module-level guard

## [2.0.0] — 2026-07-18 — Project Renaissance

### Scoring Engine v2
- 5-dimension scoring with real variance (StdDev 0.3 to 1.64)
- New Content Originality dimension: boilerplate penalty + tool richness
- Distribution statistics (mean/stddev/quartiles) in all reports
- Fixed banker's rounding bug (round to int(x+0.5))

### Gold Agent Quality
- 151 Gold agents at 100% A-grade (up from 35 at 26%)
- 10-round automated enhancement pipeline
- 152 template phrases removed via boilerplate cleaner

### NEXUS Validation
- First complete 7-phase NEXUS project (nexus-validation)
- Gate automation with JSON evidence files

### New Tools (11 scripts)
- agency CLI: 14 commands via pip install
- A/B test framework (5 cases, 90% avg)
- Telemetry: opt-in usage tracking + recommendations
- Automated enhancement pipeline (4 scripts)
- Quality Dashboard (Chart.js)

### Infrastructure
- pip install agency-agents with build-system config
- score-agents.sh: 380-line bash to 7-line wrapper
- CI thresholds recalibrated for v2 distribution

---

## [1.0.0] — 2026-07-10

### Added
- CI pipeline (`.github/workflows/ci.yml`): lint → validate → test → score gate
- `scripts/_shared/` package with `discovery`, `frontmatter`, `terminal` utilities
- `load_module()` helper for importing hyphen-named Python modules cleanly
- `jsonschema` to dev dependencies (3 schema validation tests now run)
- `pyproject.toml` with ruff, mypy, pytest, coverage configuration

### Changed
- **Breaking (internal):** Migrated `SourceFileLoader` → `importlib.util` across all scripts (Python 3.12+ compatibility)
- Unified color helpers, REPO, EXCLUDE_DIRS, frontmatter parsing via `_shared/` imports
- `get_body()` now returns original content when no frontmatter delimiters exist (defensive fallback)
- `requirements.txt` converted from UTF-16 to UTF-8

### Fixed
- `jsonschema` import causing 3 skipped schema validation tests
- Redundant `depends_on` inline parsing in `get_list_field()`
- Test monkeypatching broken by `_shared` import indirection (REPO aliasing)

### Removed
- 150+ lines of duplicated frontmatter/color/discovery code across 9 scripts
- All `importlib.machinery.SourceFileLoader` usage (deprecated in Python 3.12)
- Redundant `requirements-dev.txt`

---

## [0.1.0] — 2026-07-03

### Added
- Initial release: 1184 agent personality definitions across 50+ categories
- Agent validation (YAML frontmatter + structure checks)
- Dependency analysis (`depends_on`) with 100% coverage
- Quality scoring pipeline (A-D grades)
- Multi-tool integration: Claude Code, Cursor, Copilot, Gemini CLI, Windsurf, Codex, Kimi
- NEXUS multi-agent orchestration framework (7-phase pipeline)
- AGENTS.json index generation
