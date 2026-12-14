from pathlib import Path
from threading import Event
import tempfile
import unittest
from unittest.mock import Mock, patch

from standalone import Library, launch, preference, set_preference


class QueueTests(unittest.TestCase):
    def test_resolve_launch_uses_normal_window(self):
        with patch('standalone.Path.is_file', return_value=True), patch('standalone.subprocess.Popen') as spawn:
            launch()
        args = spawn.call_args.args[0]
        self.assertEqual(len(args), 1)
        self.assertEqual(Path(args[0]).name, 'Resolve.exe')

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)
        self.resolve = Mock()
        self.pm = self.resolve.GetProjectManager.return_value
        self.pm.GetCurrentDatabase.return_value = {'DbName': 'Fixture'}
        self.pm.GetCurrentFolder.return_value = 'A'
        self.pm.GetProjectListInCurrentFolder.return_value = ['One', 'Two']
        self.pm.GetFolderListInCurrentFolder.return_value = []
        self.pm.GetProjectAttributesInCurrentFolder.return_value = {
            n: {'liveCollaborationMode': 'single_user'} for n in ['One', 'Two']}
        self.pm.GetCurrentProject.return_value = None
        self.projects = {}
        self.target = self.dir/'clip.wav'
        self.target.write_bytes(b'test')
        self.paths = {}
        for name in ('One', 'Two'):
            project = Mock()
            self.projects[name] = project
            project.GetName.return_value = name
            project.GetUniqueId.return_value = name
            project.IsRenderingInProgress.return_value = False
            pool = project.GetMediaPool.return_value
            clip = Mock()
            clip.GetUniqueId.return_value = 'clip'
            self.paths[name] = str(self.dir/'missing/clip.wav')
            clip.GetClipProperty.side_effect = lambda key=None, n=name: self.paths[n] if key else {'File Path': self.paths[n]}
            pool.GetRootFolder.return_value.GetClipList.return_value = [clip]
            pool.GetRootFolder.return_value.GetSubFolderList.return_value = []
            pool.RelinkClips.side_effect = lambda clips, folder, n=name: self.paths.update({n: str(self.target)})

        def load(name):
            self.pm.GetCurrentProject.return_value = self.projects[name]
            return self.projects[name]

        def close(project):
            self.pm.GetCurrentProject.return_value = None
            return True

        self.pm.LoadProject.side_effect = load
        self.pm.CloseProject.side_effect = close
        self.lib = Library()
        self.lib.connection = Mock(return_value=self.resolve)
        self.lib.browse('connect')
        self.emit = Mock()
        self.cancel = Event()

    def scan(self):
        rows = self.lib.scan(['One', 'Two'], self.emit, self.cancel)
        self.assertEqual(len(rows), 2)
        self.pm.SaveProject.assert_not_called()
        for row in rows:
            row['target'] = str(self.target)
        self.lib.remember({'clip.wav': [str(self.target)]})
        return rows

    def test_verified_saves(self):
        self.lib.apply(self.scan(), self.emit, self.cancel)
        self.assertEqual(self.pm.SaveProject.call_count, 2)
        self.assertEqual(self.pm.CloseProject.call_count, 4)
        self.pm.ExportProject.assert_not_called()

    def test_no_switch_from_active_project(self):
        self.pm.GetCurrentProject.return_value = self.projects['One']
        with self.assertRaisesRegex(RuntimeError, 'open'):
            self.scan()
        self.pm.LoadProject.assert_not_called()
        self.pm.CloseProject.assert_not_called()

    def test_library_switch(self):
        rows = self.scan()
        self.pm.GetCurrentDatabase.return_value = {'DbName': 'Other'}
        with self.assertRaisesRegex(RuntimeError, 'library'):
            self.lib.apply(rows, self.emit, self.cancel)
        self.pm.SaveProject.assert_not_called()

    def test_replaced_media(self):
        rows = self.scan()
        self.target.write_bytes(b'changed')
        with self.assertRaisesRegex(RuntimeError, 'changed'):
            self.lib.apply(rows, self.emit, self.cancel)
        self.pm.SaveProject.assert_not_called()

    def test_bad_backup(self):
        self.pm.ExportProject.return_value = False
        with self.assertRaisesRegex(RuntimeError, 'Backup'):
            self.lib.apply(self.scan(), self.emit, self.cancel, self.dir)
        self.pm.SaveProject.assert_not_called()
        self.projects['One'].GetMediaPool.return_value.RelinkClips.assert_not_called()

    def test_failed_readback(self):
        self.projects['One'].GetMediaPool.return_value.RelinkClips.side_effect = None
        with self.assertRaisesRegex(RuntimeError, 'verified'):
            self.lib.apply(self.scan(), self.emit, self.cancel)
        self.pm.SaveProject.assert_not_called()
        self.assertEqual(self.pm.GetCurrentProject(), self.projects['One'])

    def test_stop_between_projects(self):
        self.pm.SaveProject.side_effect = lambda: self.cancel.set() or True
        self.lib.apply(self.scan(), self.emit, self.cancel)
        self.assertEqual(self.pm.SaveProject.call_count, 1)
        self.projects['Two'].GetMediaPool.return_value.RelinkClips.assert_not_called()

    def test_installer_default_and_user_override(self):
        cfg = self.dir/'settings.json'
        marker = self.dir/'standalone-default.txt'
        with patch('standalone.default_path', return_value=marker):
            self.assertTrue(preference(cfg))
            marker.write_text('0-123')
            self.assertFalse(preference(cfg))
            set_preference(cfg, True)
            self.assertTrue(preference(cfg))
            set_preference(cfg, False)
            self.assertFalse(preference(cfg))
            marker.write_text('1-456')
            self.assertTrue(preference(cfg))
            self.assertFalse(cfg.exists())


    def test_installer_matches_integration_help(self):
        from xml.etree import ElementTree
        from tools.build_installer import setup_layout
        from standalone_help import SUMMARY, DETAILS
        layout = ElementTree.fromstring(setup_layout())
        texts = [node.get('Text') or node.text for node in layout.iter()]
        self.assertIn(SUMMARY, texts)
        for item in DETAILS:
            self.assertIn(item['title'], texts)
            self.assertIn(item['body'], texts)

    def test_setup_pages_show_options_separately(self):
        from xml.etree import ElementTree
        from tools.build_installer import setup_layout
        root = ElementTree.fromstring(setup_layout())
        # Only the separate running-apps popup has a variable-length process list.
        process_lists = [e for e in root.iter() if e.tag.endswith('ScrollViewer')
                         and e.find("./*[@Name='Processes']") is not None]
        self.assertEqual([e for e in root.iter() if e.tag.endswith(('ScrollViewer', 'Expander'))], process_lists)
        home = root.find(".//*[@Name='HomePage']")
        options = root.find(".//*[@Name='Fit']")
        self.assertFalse(any(e.tag.endswith(('ScrollViewer', 'Expander')) for e in options.iter()))
        self.assertIsNotNone(options.find(".//*[@Name='Primary']"))
        self.assertIsNotNone(options.find(".//*[@Name='StandalonePage']//*[@Name='StartMenu']"))
        for name in ('StandalonePage', 'McpPage', 'ResultsPage', 'Launch', 'McpResult', 'Uninstall', 'RemovalChoices'):
            self.assertEqual(options.find(".//*[@Name='%s']" % name).get('Visibility'), 'Collapsed')
        for name in ('Folder', 'StandaloneButton', 'McpButton'):
            self.assertIsNotNone(home.find(".//*[@Name='%s']" % name))
        for name in ('Standalone', 'Mcp'):
            self.assertIsNone(home.find(".//*[@Name='%s']" % name))
            self.assertIsNotNone(options.find(".//*[@Name='%sPage']//*[@Name='%s']" % (name, name)))

    def test_installer_milestones_and_hidden_registration(self):
        engine = (Path(__file__).resolve().parents[1] / 'packaging' / 'installer.nsi').read_text(encoding='utf-8')
        milestones = [line.strip() for line in engine.splitlines() if '!insertmacro ReportStage' in line]
        self.assertEqual(milestones, ['!insertmacro ReportStage %d' % i for i in range(1, 5)] * 2)
        commands = [line.strip() for line in engine.splitlines() if 'powershell.exe' in line.lower()]
        self.assertEqual(len(commands), 2)
        for command in commands:
            self.assertTrue(command.startswith('nsExec::Exec '))
            self.assertIn('-NonInteractive -WindowStyle Hidden', command)

    def test_file_activity_and_cleanup_defaults(self):
        from xml.etree import ElementTree
        from tools.build_installer import file_actions, setup_layout
        layout = ElementTree.fromstring(setup_layout())
        for name in ('DeleteSettings', 'DeleteIndex'):
            self.assertEqual(layout.find(".//*[@Name='%s']" % name).get('IsChecked', 'False'), 'False')
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            payload = folder / 'payload'
            (payload / '_internal').mkdir(parents=True)
            (payload / '_internal' / 'sample.dll').touch()
            (payload / 'MultiDiskSearchCLI.exe').touch()
            file_actions(folder, payload)
            names = (folder / 'activity.txt').read_text().splitlines()
            copy = (folder / 'copy.nsh').read_text(encoding='utf-8-sig')
            remove = (folder / 'remove.nsh').read_text(encoding='utf-8-sig')
            index = names.index('_internal/sample.dll')
            self.assertIn('!insertmacro Activity %d 1' % index, copy)
            self.assertIn('!insertmacro Activity %d 2' % index, remove)
            self.assertNotIn('MultiDiskSearchCLI.exe', copy)
            self.assertNotIn('RMDir /r', remove)
