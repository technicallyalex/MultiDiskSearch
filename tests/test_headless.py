import io
import json
from pathlib import Path
import tempfile
from threading import Event
import unittest
from unittest.mock import Mock

from headless import Headless, serve_stdio
from search_engine import search


class HeadlessTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(dir=Path(__file__).resolve().parents[1])
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name) / 'media'
        self.root.mkdir()
        self.target = self.root / 'clip.mov'
        self.target.write_bytes(b'fixture')
        self.config = Path(folder.name) / 'settings.json'
        self.config.write_text(json.dumps({'roots': [str(self.root)]}), encoding='utf-8')
        self.resolve = Mock()
        self.project = self.resolve.GetProjectManager.return_value.GetCurrentProject.return_value
        self.project.GetUniqueId.return_value = 'project'
        self.project.GetName.return_value = 'Fixture'
        self.resolve.GetVersionString.return_value = 'fixture'
        self.pool = self.project.GetMediaPool.return_value
        self.clip = Mock()
        self.clip.GetUniqueId.return_value = 'clip'
        self.path = str(self.root.parent / 'missing' / self.target.name)
        self.clip.GetClipProperty.side_effect = lambda key=None: self.path if key else {'File Path': self.path}
        self.pool.GetRootFolder.return_value.GetClipList.return_value = [self.clip]
        self.pool.GetRootFolder.return_value.GetSubFolderList.return_value = []

    def test_explicit_apply_verifies_path_and_rejects_stale_plan(self):
        tool = Headless(self.config, lambda: self.resolve, allow_apply=True)
        plan = tool.search('project', 'direct')
        selection = {'0': plan['clips'][0]['candidates'][0]['path']}
        self.target.write_bytes(b'changed file')
        with self.assertRaisesRegex(ValueError, 'stale'):
            tool.apply('project', 'direct', plan['plan_id'], selection, True)
        self.pool.RelinkClips.assert_not_called()

        plan = tool.search('project', 'direct')
        readonly = Headless(self.config, lambda: self.resolve)
        with self.assertRaisesRegex(ValueError, 'allow-apply'):
            readonly.apply('project', 'direct', plan['plan_id'], selection, True)

        def relink(clips, folder):
            self.path = selection['0']
            return True

        self.pool.RelinkClips.side_effect = relink
        result = tool.apply('project', 'direct', plan['plan_id'], selection, True)
        self.assertEqual(result['clips'], [{'key': '0', 'status': 'relinked', 'path': selection['0']}])
        self.pool.RelinkClips.assert_called_once_with([self.clip], str(self.root))
        self.resolve.GetProjectManager.return_value.SaveProject.assert_not_called()

    def test_stdio_readonly_handshake_and_index_lookup_does_not_create_index(self):
        self.config.write_text(json.dumps({'roots': [str(self.root)], 'mcp_enabled': True}), encoding='utf-8')
        tool = Headless(self.config, lambda: self.resolve)
        requests = [
            {'id': 1, 'method': 'initialize', 'params': {'protocolVersion': '2025-11-25'}},
            {'method': 'notifications/initialized'},
            {'id': 2, 'method': 'tools/list'},
            {'id': 3, 'method': 'tools/call', 'params': {'name': 'search', 'arguments': {'method': 'index'}}},
        ]
        source = io.StringIO(''.join(json.dumps(dict(request, jsonrpc='2.0')) + '\n' for request in requests))
        sink = io.StringIO()
        serve_stdio(tool, source, sink)
        initialize, listing, search = map(json.loads, sink.getvalue().splitlines())
        self.assertEqual(initialize['result']['protocolVersion'], '2025-11-25')
        self.assertNotIn('apply', {tool['name'] for tool in listing['result']['tools']})
        self.assertEqual(search['result']['structuredContent']['clips'][0]['status'], 'coverage_limited')
        self.assertFalse((self.config.parent / 'Index').exists())

    def test_access_changes_on_an_open_mcp_connection(self):
        connect = Mock(return_value=self.resolve)
        tool = Headless(self.config, connect)

        def messages():
            yield '{"jsonrpc":"2.0","id":1,"method":"initialize"}'
            yield '{"jsonrpc":"2.0","method":"notifications/initialized"}'
            for number, enabled in enumerate((None, True, False), 2):
                if enabled is not None:
                    self.config.write_text(json.dumps({'mcp_enabled': enabled}), encoding='utf-8')
                yield json.dumps(dict(jsonrpc='2.0', id=number, method='tools/call', params={'name': 'identity'}))

        sink = io.StringIO()
        serve_stdio(tool, messages(), sink)
        replies = [json.loads(line)['result'] for line in sink.getvalue().splitlines()]
        self.assertEqual([item['isError'] for item in replies[1:]], [True, False, True])
        connect.assert_called_once()

    def test_saved_roots_index_lookup_and_live_fallback(self):
        duplicate = self.root / 'Duplicate' / self.target.name
        duplicate.parent.mkdir()
        duplicate.write_bytes(b'other clip')
        index = self.config.parent / 'Index'
        _, errors, stopped = search([str(self.root)], set(), Event(), index_folder=str(index), refresh=True)
        self.assertEqual((errors, stopped), ([], False))
        before = (index / 'files.sqlite3').read_bytes()
        tool = Headless(self.config, lambda: self.resolve, allow_apply=True)
        plan = tool.search('project', 'index')
        self.assertEqual(plan['clips'][0]['status'], 'review')
        self.assertEqual({c['path'] for c in plan['clips'][0]['candidates']}, {str(self.target), str(duplicate)})
        with self.assertRaisesRegex(ValueError, 'exact candidate'):
            tool.apply('project', 'index', plan['plan_id'], {'0': self.path}, True)
        self.pool.RelinkClips.assert_not_called()

        self.target.unlink()
        duplicate.unlink()
        replacement = self.root / 'Moved' / self.target.name
        replacement.parent.mkdir()
        replacement.write_bytes(b'fixture')
        plan = tool.search('project', 'index_first')
        self.assertEqual(plan['clips'][0]['candidates'][0]['path'], str(replacement))
        self.assertFalse(plan['clips'][0]['coverage_limited'])
        self.assertEqual((index / 'files.sqlite3').read_bytes(), before)

    def test_mcp_write_protection_live_revocation(self):
        tool = Headless(self.config, lambda: self.resolve, allow_apply=True)
        plan = tool.search('project', 'direct')
        args = dict(scope='project', method='direct', plan_id=plan['plan_id'],
                    selections={'0':str(self.target)}, confirm=True)
        self.pool.RelinkClips.side_effect = lambda *_: setattr(self, 'path', str(self.target))

        def messages():
            yield '{"jsonrpc":"2.0","id":1,"method":"initialize"}'
            yield '{"jsonrpc":"2.0","method":"notifications/initialized"}'
            for i, grant in enumerate([None, True, False, 'true', True], 1):
                settings = {'roots':[str(self.root)], 'mcp_enabled':True}
                if grant is not None:
                    settings['mcp_allow_writes'] = grant
                self.config.write_text(json.dumps(settings))
                yield json.dumps(dict(jsonrpc='2.0', id=i*10, method='tools/list'))
                yield json.dumps(dict(jsonrpc='2.0', id=i*10+1, method='tools/call', params=dict(name='identity')))
                if i != 2:
                    yield json.dumps(dict(jsonrpc='2.0', id=i*10+2, method='tools/call', params=dict(name='apply',arguments=args)))
        sink = io.StringIO()
        serve_stdio(tool, messages(), sink)
        replies = {r['id']:r['result'] for r in map(json.loads,sink.getvalue().splitlines())}
        for i in range(1,6):
            allowed = i in (2,5)
            self.assertEqual('apply' in [t['name'] for t in replies[i*10]['tools']], allowed)
            self.assertEqual(replies[i*10+1]['structuredContent']['apply_enabled'],allowed)
            if not allowed:
                self.assertTrue(replies[i*10+2]['isError'])
                self.assertIn('read-only',replies[i*10+2]['content'][0]['text'])
        self.assertFalse(replies[52]['isError'])
        self.pool.RelinkClips.assert_called_once()
        self.assertFalse(Headless(self.config).can_apply())

    def test_mcp_block_during_relink_stops_native_retries(self):
        self.config.write_text(json.dumps(dict(roots=[str(self.root)], mcp_enabled=True, mcp_allow_writes=True)))
        tool = Headless(self.config, lambda: self.resolve, allow_apply=True)
        tool.mcp = True
        other = Mock()
        other.GetUniqueId.return_value = 'other'
        other.GetClipProperty.side_effect = self.clip.GetClipProperty.side_effect
        self.pool.GetRootFolder.return_value.GetClipList.return_value = [self.clip, other]
        plan = tool.search('project','direct')
        def revoke(*args):
            self.config.write_text(json.dumps(dict(mcp_enabled=True, mcp_allow_writes=False)))
        self.pool.RelinkClips.side_effect = revoke
        result = tool.apply('project','direct',plan['plan_id'],{'0':str(self.target),'1':str(self.target)}, True)
        self.pool.RelinkClips.assert_called_once()
        self.assertEqual(len(result['clips']),2)
        for clip in result['clips']:
            self.assertIn('read-only',clip['error'])
