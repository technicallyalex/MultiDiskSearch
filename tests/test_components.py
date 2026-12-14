import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import mcp_access


class ComponentTests(unittest.TestCase):
    def test_component_consent(self):
        with tempfile.TemporaryDirectory() as tmp, patch('sys.frozen', True, create=True), \
                patch('sys.executable', str(Path(tmp) / 'MultiDiskSearch.exe')):
            root = Path(tmp)
            old = {'mcp_enabled': True}
            self.assertFalse(mcp_access.permitted(old))
            (root / 'MultiDiskSearchCLI.exe').touch()
            (root / '_internal').mkdir()
            panel = root / '_internal/McpPanel.qml'
            panel.touch()
            marker = root / 'mcp-install.id'
            marker.write_text('legacy')
            self.assertTrue(mcp_access.permitted(old))
            marker.write_text('123')
            self.assertFalse(mcp_access.permitted(old))
            enabled = dict(old, mcp_install='123')
            self.assertTrue(mcp_access.permitted(enabled))
            panel.unlink()
            self.assertFalse(mcp_access.permitted(enabled))
            panel.touch()
            marker.write_text('456')
            self.assertFalse(mcp_access.permitted(enabled))
