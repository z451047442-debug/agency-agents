"""Single source of truth for tool-specific slug normalization.

DSH (DeepSeek Harness) skill names must match a strict kebab-case regex
(``^[a-z0-9]+(?:-[a-z0-9]+)*$``). Several agent ids in this repo start with an
underscore (``_solution-*``), so conversion and installation MUST derive the
on-disk slug through the same function to avoid a mismatch that silently skips
those agents.

The renderer (``convert.py``) and both installers (``install.py`` and the Bash
``lib.sh``, mirrored as ``dsh_norm``) call this logic so the converter directory
name and the installer slug are always identical.
"""

import re

# DSH's skill-name contract; see packages/skill/skill/src/index.ts.
DSH_SKILL_NAME_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")

_NON_SLUG = re.compile(r"[^a-z0-9]+")
_MULTI_DASH = re.compile(r"-{2,}")


def dsh_skill_name(agent_id: str) -> str:
    """Normalize an agent id into a DSH-legal kebab-case skill name.

    The ``agency-`` prefix is added by the caller (converter/installer), not
    here, so the function stays pure and independently testable.

    Raises ValueError if the result cannot satisfy DSH's regex (e.g. empty id).
    """
    s = agent_id.lower()
    s = _NON_SLUG.sub("-", s)
    s = _MULTI_DASH.sub("-", s)
    s = s.strip("-")
    if not DSH_SKILL_NAME_RE.fullmatch(s):
        raise ValueError(f"cannot normalize {agent_id!r} into a DSH skill name")
    return s
