"""Tests for scripts/check-tools.sh — the single-source-of-truth gate."""

import shutil
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


def _run_check_tools(cwd: Path) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["bash", "scripts/check-tools.sh"],
        cwd=str(cwd), capture_output=True, text=True, timeout=180,
    )


def test_check_tools_passes_on_repo():
    r = _run_check_tools(REPO)
    assert r.returncode == 0, r.stdout + r.stderr
    assert "PASSED" in r.stdout


def test_check_tools_catches_missing_converter(tmp_path):
    """Check 5: dropping a renderer from convert.py must fail the gate.

    This makes the 'negative self-test' a tracked regression guard: a tool in
    tools.json whose format is renderable but absent from convert.CONVERTERS
    must be reported, not silently pass.
    """
    for name in ("scripts", "schemas"):
        shutil.copytree(REPO / name, tmp_path / name)
    shutil.copy(REPO / "tools.json", tmp_path / "tools.json")
    conv = tmp_path / "scripts" / "convert.py"
    src = conv.read_text(encoding="utf-8")
    # Remove the dsh entry from CONVERTERS (simulate a wiring regression).
    patched = src.replace('    "dsh":          convert_dsh,\n', "")
    assert patched != src, "expected dsh entry in CONVERTERS"
    conv.write_text(patched, encoding="utf-8")

    r = _run_check_tools(tmp_path)
    assert r.returncode != 0
    assert "cannot render" in (r.stdout + r.stderr)
