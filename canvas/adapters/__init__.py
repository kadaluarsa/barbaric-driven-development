"""Native host adapters for the C0 session bridge."""
from __future__ import annotations

from .base import HostAdapter, UnsupportedHostError

HOSTS = ("codex", "claude-code")


def make_adapter(host: str) -> HostAdapter:
    if host == "codex":
        from .codex import CodexAppServerAdapter
        return CodexAppServerAdapter()
    if host == "claude-code":
        from .claude_code import ClaudeCodeAdapter
        return ClaudeCodeAdapter()
    raise UnsupportedHostError(f"unavailable: unknown host {host!r}")
