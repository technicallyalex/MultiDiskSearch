"""Bind per-user access to the current optional component installation."""
from pathlib import Path
import sys


def installation():
    if not getattr(sys, 'frozen', False):
        return 'development'
    folder = Path(sys.executable).parent
    if not (folder / 'MultiDiskSearchCLI.exe').is_file() or not (folder / '_internal/McpPanel.qml').is_file():
        return ''
    try:
        return (folder / 'mcp-install.id').read_text(encoding='ascii').strip()
    except (OSError, UnicodeError):
        return ''


def permitted(settings):
    current = installation()
    return bool(current and settings.get('mcp_enabled') is True and
                settings.get('mcp_install', 'legacy' if current == 'legacy' else 'development') == current)


def writes_permitted(settings):
    return permitted(settings) and settings.get('mcp_allow_writes') is True
