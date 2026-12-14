import os
os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
import tempfile
import unittest
from pathlib import Path
from threading import Event
PROJECT_ROOT = Path(__file__).resolve().parents[1]
from unittest.mock import Mock, patch
from PySide6.QtCore import QObject, QMetaObject, QUrl, QEventLoop, QTimer
from PySide6.QtTest import QTest
from PySide6.QtGui import QGuiApplication
from PySide6.QtNetwork import QNetworkReply
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from qt_app import Controller, load_fonts, brand_icon
from search_engine import search, search_index_first


class QuickTests(unittest.TestCase):
    def mcp_tab(self, window):
        tabs = window.findChild(QObject, 'settingsTabs')
        for item in tabs.property('contentItem').childItems():
            if item.objectName() == 'mcpTab':
                return item
            for child in item.childItems():
                if child.objectName() == 'mcpTab':
                    return child
        self.fail('MCP tab unavailable')

    def test_mcp_tab_fits_each_access_state(self):
        QQuickStyle.setStyle('Basic')
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp, patch('mcp_access.installation', return_value='fixture'):
            controller = Controller(None, Path(temp) / 'settings.json', monitor=False)
            engine = QQmlApplicationEngine()
            engine.rootContext().setContextProperty('backend', controller)
            engine.load(QUrl.fromLocalFile(str(PROJECT_ROOT / 'Main.qml')))
            window = engine.rootObjects()[0]
            window.resize(1000, 620)
            dialog = window.findChild(QObject, 'indexDialog')
            QMetaObject.invokeMethod(dialog, 'open')
            window.findChild(QObject, 'settingsTabs').setProperty('currentIndex', 1)
            QTest.qWait(80)
            button = self.mcp_tab(window)
            choice = window.findChild(QObject, 'duplicateChoice')
            workers = window.findChild(QObject, 'workerChoice')
            self.assertFalse(choice.property('visible'))
            self.assertFalse(workers.property('visible'))
            width = button.property('width')
            colors = set()
            for state in ('Off', 'Read-only', 'Relinking allowed'):
                controller.setMcpEnabled(state != 'Off')
                if state == 'Relinking allowed':
                    controller.setMcpBlocked(False)
                QTest.qWait(60)
                self.assertEqual(button.property('stateText'), state)
                self.assertEqual(button.property('width'), width)
                colors.add(button.property('dotColor').name())
                self.assertTrue(button.property('visible'))
                self.assertAlmostEqual(button.property('width'), button.property('implicitWidth'), delta=1)
                self.assertLess(button.property('width'), dialog.property('width') / 3)
            self.assertEqual(len(colors), 3)
            window.close()
            engine.deleteLater()
            QTest.qWait(20)

    def test_candidate_thumbnails_update_their_rows_without_resetting_the_picker(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            controller.receive('rows', [dict(key='0', name='clip.mov', old='X:/clip.mov', target='',
                                             status='Searching', thumbnail='', previewLabel='')])
            paths = ['E:/clip.mov', 'F:/clip.mov', 'G:/clip.mov']
            controller.receive('matched', ({'clip.mov': set(paths)}, [], False))
            controller.showCandidates(0)
            model = controller.candidateModel
            changed = Mock()
            reset = Mock()
            model.dataChanged.connect(changed)
            model.modelReset.connect(reset)
            previews = dict(zip(paths, ['data:image/jpeg;base64,first', 'data:image/jpeg;base64,second', '']))
            with patch('qt_app.file_thumbnail', side_effect=lambda path, cancel: previews[path]):
                controller.loadCandidatePreviews()
                self.assertTrue(controller._candidate_preview_worker.wait(5000))
                app.processEvents()
            for index, path in enumerate(paths):
                self.assertEqual(model.data(model.index(index), model.entry_role),
                                 dict(path=path, folder=path[:2], thumbnail=previews[path], loading=False,
                                      mediaKind='video', metadata='File details unavailable'))
            self.assertEqual(changed.call_count, 3)
            reset.assert_not_called()
            self.assertFalse(controller.rows[0]['target'])

    def test_duplicate_policy_prefers_preserved_parent_folders_and_leaves_ties(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            config = Path(temp) / 'settings.json'
            controller = Controller(Mock(), config)
            original = 'X:/Project/Camera/Card01/clip.mov'
            closest = r'\\MediaServer\Archive\Backup\PROJECT\Camera\CARD01\clip.mov'
            partial = 'E:/Other/Card01/clip.mov'
            unrelated = 'F:/Downloads/clip.mov'
            row = dict(key='0', name='clip.mov', old=original, target='', status='Searching',
                       thumbnail='', previewLabel='')
            controller.receive('rows', [row])
            matches = {'clip.mov': {unrelated, partial, closest}}
            controller.receive('matched', (matches, [], False))
            self.assertEqual(controller.duplicatePolicy, 'manual')
            self.assertFalse(controller.rows[0]['target'])
            picker = Mock()
            controller.candidatesReady.connect(picker)
            controller.showCandidates(0)
            picker.assert_called_once_with([closest, partial, unrelated], 0)

            controller.setDuplicatePolicy('closest')
            self.assertEqual(Controller(Mock(), config).duplicatePolicy, 'closest')
            self.assertFalse(controller.rows[0]['target'], 'The setting applies to the next search')
            controller.receive('matched', (matches, [], False))
            self.assertEqual(controller.rows[0]['target'], closest)
            self.assertEqual(controller.rows[0]['status'], 'Closest path')
            matches['clip.mov'].add('F:/Archive/Project/Camera/Card01/clip.mov')
            controller.receive('matched', (matches, [], False))
            self.assertFalse(controller.rows[0]['target'])
            controller.receive('matched', ({'clip.mov': {unrelated, 'G:/Other/clip.mov'}}, [], False))
            self.assertFalse(controller.rows[0]['target'])

    def test_scroll_position_survives_progress_index_and_preview_updates(self):
        QQuickStyle.setStyle('Basic')
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            controller._roots = [dict(name=f'Disk {i}', path=f'E:/Footage/{i}') for i in range(25)]
            controller.rootsChanged.emit()
            controller.receive('rows', [dict(key=str(i), name=f'Clip {i}', old=f'X:/{i}.mov', target='',
                                             status='Searching', thumbnail='', previewLabel='') for i in range(25)])
            engine = QQmlApplicationEngine()
            warnings = []
            engine.warnings.connect(lambda errors: warnings.extend(e.toString() for e in errors))
            engine.rootContext().setContextProperty('backend', controller)
            engine.load(QUrl.fromLocalFile(str(PROJECT_ROOT / 'Main.qml')))
            self.assertTrue(engine.rootObjects(), warnings)
            window = engine.rootObjects()[0]
            locations = window.findChild(QObject, 'searchLocations')
            media = window.findChild(QObject, 'missingMedia')
            dialog = window.findChild(QObject, 'indexDialog')
            indexed = window.findChild(QObject, 'indexedLocations')
            QMetaObject.invokeMethod(dialog, 'open')
            QTest.qWait(100)
            tabs = window.findChild(QObject, 'settingsTabs')
            self.assertTrue(indexed.property('visible'))
            tabs.setProperty('currentIndex', 1)
            QTest.qWait(50)
            opener = window.findChild(QObject, 'standaloneButton')
            panel = window.findChild(QObject, 'standaloneDialog')
            self.assertTrue(opener.property('visible'))
            QMetaObject.invokeMethod(opener, 'click')
            QTest.qWait(80)
            self.assertTrue(panel.property('visible'))
            self.assertTrue(controller.standaloneEnabled)
            mode = window.findChild(QObject, 'standaloneToggle')
            with patch('standalone.default_path', return_value=Path(temp) / 'standalone-default.txt'):
                self.assertTrue(mode.property('visible'))
                QMetaObject.invokeMethod(mode, 'click')
                self.assertFalse(Controller(None, controller.config).connected)
                self.assertTrue(controller.connected)
                QMetaObject.invokeMethod(mode, 'click')
                self.assertTrue(Controller(None, controller.config).isStandalone)
                QMetaObject.invokeMethod(panel, 'close')
                self.assertTrue(dialog.property('visible'))
            button = self.mcp_tab(window)
            self.assertEqual(button.property('stateText'), 'Off')
            panel = window.findChild(QObject, 'mcpSettings')
            self.assertTrue(panel.property('visible'))
            toggle = window.findChild(QObject, 'mcpToggle')
            prompt = window.findChild(QObject, 'mcpPrompt').property('text')
            for part in (controller.mcpCommand, 'stdio', 'Argument: mcp', 'identity', 'read-only'):
                self.assertIn(part, prompt)
            self.assertNotIn('--allow-apply', prompt)
            copy = window.findChild(QObject, 'copyMcpPrompt')
            with patch('qt_app.QGuiApplication') as gui:
                gui.clipboard.return_value.text.return_value = prompt
                QMetaObject.invokeMethod(copy, 'click')
                gui.clipboard.return_value.setText.assert_called_once_with(prompt)
                self.assertEqual(copy.property('text'), 'Copied')
                gui.clipboard.return_value.text.return_value = ''
                QMetaObject.invokeMethod(copy, 'click')
                self.assertEqual(window.findChild(QObject, 'mcpPrompt').property('selectedText'), prompt)
            self.assertTrue(toggle.property('visible'))
            self.assertFalse(window.findChild(QObject, 'mcpBlockWrites').property('enabled'))
            self.assertFalse(controller.mcpEnabled)
            self.assertFalse(toggle.property('checked'))
            QMetaObject.invokeMethod(toggle, 'click')
            self.assertTrue(Controller(Mock(), controller.config).mcpEnabled)
            self.assertEqual(button.property('stateText'), 'Read-only')
            self.assertTrue(copy.property('visible'))
            self.assertTrue(toggle.property('visible'))
            block = window.findChild(QObject, 'mcpBlockWrites')
            self.assertTrue(block.property('visible'))
            self.assertTrue(block.property('checked'))
            QMetaObject.invokeMethod(block, 'click')
            self.assertTrue(controller.mcpBlocked)
            cancel = window.findChild(QObject, 'cancelMcpWrites')
            self.assertTrue(cancel.property('visible'))
            QMetaObject.invokeMethod(cancel, 'click')
            self.assertTrue(controller.mcpBlocked)
            QMetaObject.invokeMethod(block, 'click')
            QMetaObject.invokeMethod(window.findChild(QObject, 'confirmMcpWrites'), 'click')
            self.assertFalse(block.property('checked'))
            self.assertEqual(button.property('stateText'), 'Relinking allowed')
            other = Controller(Mock(), controller.config)
            self.assertFalse(other.mcpBlocked)
            self.assertIn('--allow-apply',window.findChild(QObject, 'mcpPrompt').property('text'))
            QMetaObject.invokeMethod(block, 'click')
            other.save()
            self.assertTrue(Controller(Mock(), controller.config).mcpBlocked)
            QMetaObject.invokeMethod(block, 'click')
            tabs.setProperty('currentIndex', 0)
            self.assertFalse(block.property('visible'))
            tabs.setProperty('currentIndex', 1)
            self.assertFalse(cancel.property('visible'))
            self.assertTrue(toggle.property('visible'))
            QMetaObject.invokeMethod(toggle, 'click')
            self.assertFalse(Controller(Mock(), controller.config).mcpEnabled)
            self.assertEqual(button.property('stateText'), 'Off')
            self.assertTrue(block.property('checked'))
            self.assertFalse(block.property('enabled'))
            good_settings = controller.config.read_bytes()
            controller.config.write_text('{')
            controller.refreshMcpAccess()
            self.assertTrue(controller.mcpReadError)
            self.assertEqual(button.property('stateText'), 'Settings unavailable')
            self.assertFalse(toggle.property('enabled'))
            controller.config.write_bytes(good_settings)
            controller.refreshMcpAccess()
            self.assertFalse(controller.mcpReadError)
            self.assertTrue(toggle.property('enabled'))
            self.assertTrue(dialog.property('visible'))
            tabs.setProperty('currentIndex', 0)
            QTest.qWait(50)
            self.assertGreaterEqual(indexed.property('columns'), 3)
            self.assertGreaterEqual(indexed.property('height'), 5 * indexed.property('cellHeight'))
            views = (locations, media, indexed)
            for view in views:
                self.assertEqual(view.property('count'), 25)
                view.setProperty('contentY', min(700.0, view.property('contentHeight') - view.property('height')))
            QTest.qWait(50)
            positions = [view.property('contentY') for view in views]
            self.assertTrue(all(position > 0 for position in positions), positions)
            tabs.setProperty('currentIndex', 1)
            QTest.qWait(50)
            self.assertFalse(indexed.property('visible'))
            tabs.setProperty('currentIndex', 0)
            QTest.qWait(50)
            self.assertEqual(indexed.property('contentY'), positions[2])
            for i in range(12):
                controller.receive('location', (f'e:\\footage\\{i}', dict(state='Searching', folders=i, files=i)))
                controller.receive('thumbnail', (i, '', f'Preview {i}'))
                QTest.qWait(15)
                self.assertEqual([view.property('contentY') for view in views], positions)
            controller.receive_auto('labels', (controller.indexFolder, {'e:\\footage\\5': 'Indexed 5 files'}))
            QTest.qWait(40)
            self.assertEqual([view.property('contentY') for view in views], positions)
            self.assertFalse(warnings, warnings)
            window.close()
            engine.deleteLater()
            app.processEvents()

    def test_update_check_compares_versions_and_uses_repository_link(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            for tag, status, suffix in (
                ('v1.10.0', '1.10.0 is available.', '/tag/v1.10.0'),
                ('v1.0.1', 'No newer release available.', ''),
                ('v1.2.0-rc.1', 'Could not read the release information from GitHub.', ''),
            ):
                with self.subTest(tag=tag), patch('qt_app.VERSION', '1.2.0'):
                    reply = Mock()
                    reply.error.return_value = QNetworkReply.NetworkError.NoError
                    reply.readAll.return_value = (
                        f'{{"tag_name":"{tag}","draft":false,"prerelease":false,'
                        '"html_url":"https://example.com"}'
                    ).encode()
                    controller._update_url = ''
                    controller._update_reply = reply
                    controller.finishUpdateCheck()
                    self.assertEqual(controller.updateStatus, status)
                    expected = 'https://github.com/technicallyalex/MultiDiskSearch/releases' + suffix if suffix else ''
                    self.assertEqual(controller.updateUrl, expected)
                    self.assertFalse(controller.updateChecking)

    def test_update_waits_for_install_action_and_exposes_release_details(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json', monitor=False)
            reply = Mock()
            reply.error.return_value = QNetworkReply.NetworkError.NoError
            reply.readAll.return_value = b'{"tag_name":"v9.0.0","draft":false,"prerelease":false,"body":"Fix offline relinking."}'
            controller._update_reply = reply
            asset = ('setup.exe', 'https://example.com/setup.exe', '0' * 64, 12 * 1024**2)
            with patch('qt_app.installed_app', return_value=True), patch('qt_app.installer_asset', return_value=asset), patch('qt_app.Worker') as worker:
                controller.finishUpdateCheck()
                worker.assert_not_called()
                self.assertEqual(controller.updateVersion, '9.0.0')
                self.assertEqual(controller.updateNotes, 'Fix offline relinking.')
                self.assertEqual(controller.updateSize, '12.0 MiB')
                self.assertTrue(controller.updateCanInstall)
                controller.installUpdate()
                controller.installUpdate()
                worker.return_value.start.assert_called_once()
                controller.receiveUpdate('progress', 0.42)
                self.assertEqual(controller.updateProgress, 0.42)
                controller.cancelUpdateDownload()
                controller.receiveUpdate('error', 'stopped')
                controller.finishUpdateDownload()
                self.assertEqual(controller.updateStatus, 'Update download canceled.')
                self.assertFalse(controller.updateChecking)

    def test_legacy_worker_settings_default_to_auto_and_new_overrides_persist(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            config = Path(temp) / 'settings.json'
            config.write_text('{"workers": 3}', encoding='utf-8')
            controller = Controller(Mock(), config)
            self.assertEqual(controller.maxWorkers, 0)
            controller.configureSearch('project', 'direct', 2)
            self.assertEqual(Controller(Mock(), config).maxWorkers, 2)

    def test_index_first_readies_single_matches_and_preserves_duplicate_choice(self):
        app=QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            config=Path(temp)/'settings.json'
            controller=Controller(Mock(),config)
            controller.configureSearch('timeline','index_first',3)
            self.assertEqual(Controller(Mock(),config).searchMethod,'index_first')
            self.assertEqual(controller.indexDiskSize,'0 B')
            rows=[dict(key=str(i),name=name,old='X:/'+name,target='',status='Searching',thumbnail='',previewLabel='')
                  for i,name in enumerate(('cached.mov','new.mov','duplicate.mov'))]
            controller.receive('rows',rows)
            matches = {'cached.mov':{'E:/cached.mov'},'new.mov':{'E:/new.mov'},
                       'duplicate.mov':{'E:/duplicate.mov','F:/duplicate.mov'}}
            controller.receive('matched',(matches,['Cached snapshot requires review'],False,{'new.mov'}))
            self.assertEqual(controller.rows[0]['target'],'E:/cached.mov')
            self.assertEqual(controller.rows[1]['target'],'E:/new.mov')
            self.assertEqual(controller.rows[2]['target'],'')
            self.assertEqual(controller.duplicateCount,1)
            self.assertEqual(controller.readyCount,2)
            picker = Mock()
            controller.candidatesReady.connect(picker)
            controller.showCandidates(0)
            picker.assert_not_called()
            controller.showCandidates(2)
            picker.assert_called_once_with(sorted(matches['duplicate.mov']), 2)
            controller.receive('matched',(matches,[],True))
            self.assertEqual(controller.readyCount,0)

    def test_indexed_controller_search_readies_unique_match_and_persists_options(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            root = Path(temp) / 'Footage'
            root.mkdir()
            target = root / 'clip.mov'
            target.touch()
            config = Path(temp) / 'settings.json'
            bridge = Mock()
            def request(command, **kwargs):
                if command == 'inventory':
                    return {'timeline':'Edit', 'rows':[dict(key='0',name='Clip',old='X:/missing/clip.mov',target='',status='Searching',thumbnail='',previewLabel='No preview available')]}
                return True
            bridge.request.side_effect = request
            controller = Controller(bridge,config)
            def wait():
                loop=QEventLoop()
                controller.changed.connect(lambda: loop.quit() if not controller.busy else None)
                QTimer.singleShot(5000,loop.quit)
                loop.exec()
                for worker in list(controller.workers):
                    worker.wait(1000)
                app.processEvents()
                self.assertFalse(controller.busy)
            controller.addLocation(QUrl.fromLocalFile(str(root)))
            wait()
            self.assertIn('1 files',controller.roots[0]['indexDetail'])
            controller.configureSearch('timeline','index',2)
            with patch('qt_app.file_thumbnail',return_value=''):
                controller.find()
                wait()
                self.assertEqual(controller.timelineName,'Edit')
                self.assertEqual(controller.readyCount,1)
                self.assertEqual(controller.rows[0]['target'],str(target))
            reopened=Controller(bridge,config)
            self.assertEqual((reopened.searchScope,reopened.searchMethod,reopened.maxWorkers),('timeline','index',2))
            self.assertIn('1 files',reopened.roots[0]['indexDetail'])

    def test_approved_brand_icon_renders(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        icon = brand_icon()
        self.assertFalse(icon.isNull())
        self.assertFalse(icon.pixmap(32, 32).isNull())
        self.assertFalse(icon.pixmap(256, 256).isNull())

    def test_incomplete_search_keeps_coverage_details_and_relink_retry(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            original = dict(key='0', name='Clip', old='X:/clip.mov', target='', status='Searching', thumbnail='', previewLabel='No preview available')
            unmatched = dict(original, key='1', name='Other', old='X:/other.mov')
            controller.receive('rows', [original, unmatched])
            controller.receive('matched', ({'clip.mov':{'Z:/clip.mov'}}, ['Unavailable: Y:/'], False))
            self.assertEqual(controller.rows[0]['status'], 'Match')
            self.assertEqual(controller.rows[1]['status'], 'Coverage limited')
            self.assertEqual(controller.missingCount, 1)
            self.assertEqual(controller.readyCount, 1)
            self.assertIn('Unavailable: Y:/', controller.errors)
            self.assertEqual(original['status'], 'Searching')
            controller.receive('relinked', (0, 'Source disappeared'))
            self.assertEqual(controller.rows[0]['target'], 'Z:/clip.mov')
            self.assertEqual(controller.rows[0]['relinkError'], 'Source disappeared')
            controller.configureSearch('timeline', 'index', 2)
            self.assertEqual(controller.rows[0]['target'], 'Z:/clip.mov')
            self.assertEqual(controller.searchState, 'incomplete')
            self.assertTrue(controller.scan_complete)
            controller.setFilter('Other', 'All clips')
            self.assertEqual(controller.displayRows[0]['sourceIndex'], 1)

    def test_search_banner_reports_found_sources_independently_of_coverage_notes(self):
        QQuickStyle.setStyle('Basic')
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            folder = Path(temp)
            media = folder / 'Footage'
            media.mkdir()
            rows = [dict(key=str(i), name=f'clip{i}.mov', old=f'X:/clip{i}.mov',
                         target='', status='Searching', thumbnail='', previewLabel='')
                    for i in range(22)]
            names = {row['name'] for row in rows}
            for name in names:
                (media / name).touch()
            roots = [str(media)]
            index_folder = str(folder / 'Index')
            _, errors, stopped = search(roots, set(), Event(), index_folder=index_folder, refresh=True)
            self.assertEqual((errors, stopped), ([], False))
            result = search_index_first(roots, names, Event(), index_folder=index_folder)
            self.assertIn('Cached snapshot', '\n'.join(result[1]))
            self.assertEqual(result[3], set())

            controller = Controller(Mock(), folder / 'settings.json')
            controller._last_search_method = 'index_first'
            controller._searched_locations = 1
            engine = QQmlApplicationEngine()
            warnings = []
            engine.warnings.connect(lambda errors: warnings.extend(e.toString() for e in errors))
            engine.rootContext().setContextProperty('backend', controller)
            engine.load(QUrl.fromLocalFile(str(PROJECT_ROOT / 'Main.qml')))
            self.assertTrue(engine.rootObjects(), '\n'.join(warnings))
            root = engine.rootObjects()[0]
            banner = root.findChild(QObject, 'coverageStatus')
            summary = root.findChild(QObject, 'matchSummary')
            fallback = root.findChild(QObject, 'directSearchFallback')
            controller.receive('rows', rows)
            controller.receive('matched', result)
            controller.receive('phase', ('Loading previews', 22, 22))
            controller.receive('finished', None)
            self.assertEqual(controller.searchState, 'complete')
            self.assertEqual(controller.phase, 'Complete')
            self.assertIn('Cached snapshot', controller.errors)
            self.assertEqual(banner.property('text'), 'All sources found')
            self.assertEqual(summary.property('text'), '22 ready')
            self.assertFalse(fallback.property('visible'))

            incomplete_matches = dict(result[0], **{'clip0.mov': set()})
            controller.receive('matched', (incomplete_matches, result[1], False, set()))
            self.assertEqual(banner.property('text'), 'Search coverage limited')
            self.assertEqual(summary.property('text'), '21 ready  ·  1 still missing')
            self.assertTrue(fallback.property('visible'))
            controller.receive('matched', (incomplete_matches, result[1], False, {'clip0.mov'}))
            self.assertEqual(banner.property('text'), 'Search complete')
            self.assertEqual(controller.rows[0]['status'], 'Not found')
            self.assertFalse(fallback.property('visible'))
            controller.receive('matched', (result[0], result[1], True, set()))
            self.assertEqual(banner.property('text'), 'Search stopped')
            self.assertFalse(summary.property('visible'))
            self.assertFalse(warnings, '\n'.join(warnings))
            root.close()
            engine.deleteLater()
            app.processEvents()

    def test_progress_does_not_reset_models(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            resets = []
            controller.rowsChanged.connect(lambda: resets.append(True))
            controller.receive('counts', (25, 100))
            self.assertEqual(resets, [])
            self.assertEqual(controller.completed, 25)

    def test_malformed_saved_locations_are_recoverable(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            config = Path(temp) / 'settings.json'
            config.write_text('{"roots": ["Z:/", null]}')
            controller = Controller(Mock(), config)
            self.assertEqual(controller.roots, [])
            self.assertIn('Could not load', controller.status)

    def test_async_search_previews_and_relink_progress(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            path = str(Path(temp) / 'clip.mov')
            Path(path).touch()
            bridge = Mock()
            def request(command, **kwargs):
                if command == 'inventory':
                    return [dict(key='0', name='Clip', old='X:/missing/clip.mov', target='', status='Searching', thumbnail='', previewLabel='No preview available')]
                if command == 'relink_batch':
                    return dict.fromkeys(item['key'] for item in kwargs['items'])
                return ''
            bridge.request.side_effect = request
            controller = Controller(bridge, Path(temp) / 'settings.json')
            controller._roots = [dict(name='Media', path=temp)]
            def wait_finished():
                loop = QEventLoop()
                controller.changed.connect(lambda: loop.quit() if not controller.busy else None)
                QTimer.singleShot(5000, loop.quit)
                loop.exec()
                for worker in list(controller.workers):
                    worker.wait(1000)
                app.processEvents()
                self.assertFalse(controller.busy)
            with patch('qt_app.file_thumbnail', return_value='data:image/jpeg;base64,test'):
                controller.find()
                wait_finished()
            self.assertTrue(controller.scan_complete)
            self.assertEqual(controller.rows[0]['target'], path)
            self.assertEqual(controller.completed, controller.total)
            self.assertEqual(controller.rows[0]['previewLabel'], 'Found source preview')
            controller.relink()
            wait_finished()
            self.assertEqual(controller.rows[0]['status'], 'Relinked')
            self.assertEqual(controller.rows[0]['relinkedPath'], path)
            self.assertEqual((controller.readyCount, controller.unresolvedCount, controller.relinkedCount), (0, 0, 1))
            self.assertEqual((controller.completed, controller.total), (1, 1))

    def test_relink_groups_by_destination_and_stops_between_batches(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            bridge = Mock()
            controller = Controller(bridge, Path(temp) / 'settings.json')
            rows = [dict(key=str(i), name=f'clip{i}.mov', old=f'X:/clip{i}.mov',
                         target=f'Z:/Card{folder}/clip{i}.mov', status='Match', thumbnail='', previewLabel='')
                    for i, folder in enumerate((1, 2, 1, 1))]
            controller.receive('rows', rows)
            controller.scan_complete = True

            def request(command, **kwargs):
                if command == 'validate_scope':
                    return True
                keys = [item['key'] for item in kwargs['items']]
                self.assertEqual(keys, ['0', '2'])
                controller.cancel.set()
                return {'0': None, '2': 'Could not verify'}

            bridge.request.side_effect = request
            with patch('qt_app.RELINK_BATCH_SIZE', 2), patch.object(controller, 'start') as start:
                controller.relink()
                start.call_args.args[0](controller.receive)
            self.assertEqual(bridge.request.call_count, 2)
            self.assertEqual([row['status'] for row in controller.rows],
                             ['Relinked', 'Match', 'Relink failed', 'Match'])
            self.assertEqual((controller.completed, controller.total), (2, 4))
            self.assertIn('2 not attempted', controller.status)

    def test_relink_confirmation_requires_every_clip_and_waits_for_work_to_finish(self):
        QQuickStyle.setStyle('Basic')
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            rows = [dict(key=str(i), name=f'clip{i}.mov', old=f'X:/clip{i}.mov',
                         target='', status='Searching', thumbnail='', previewLabel='')
                    for i in range(3)]
            controller.receive('rows', rows)
            controller.receive('matched', ({'clip0.mov': {'Z:/clip0.mov'},
                                             'clip1.mov': {'Z:/clip1.mov'}}, [], False))
            engine = QQmlApplicationEngine()
            engine.rootContext().setContextProperty('backend', controller)
            engine.load(QUrl.fromLocalFile(str(PROJECT_ROOT / 'Main.qml')))
            self.assertTrue(engine.rootObjects())
            root = engine.rootObjects()[0]
            confirmation = root.findChild(QObject, 'relinkConfirmation')
            close = root.findChild(QObject, 'closeAfterRelink')
            self.assertIsNotNone(confirmation)
            self.assertFalse(confirmation.property('visible'))

            controller.receive('relinked', (0, 'Relinked'))
            controller.receive('relinked', (1, 'Resolve did not confirm the target.'))
            self.assertFalse(confirmation.property('visible'))
            controller.receive('relinked', (1, 'Relinked'))
            self.assertFalse(confirmation.property('visible'))  # One clip is still missing.

            controller._rows[2].update(target='Z:/clip2.mov', status='Match')
            controller._busy = True
            controller.changed.emit()
            controller.receive('relinked', (2, 'Relinked'))
            self.assertFalse(confirmation.property('visible'))
            controller.receive('finished', None)
            self.assertTrue(confirmation.property('visible'))
            self.assertFalse(root.findChild(QObject, 'coverageStatus').property('visible'))
            self.assertEqual(close.property('text'), 'Close MultiDiskSearch')
            self.assertTrue(QMetaObject.invokeMethod(close, 'clicked'))
            self.assertFalse(root.property('visible'))
            engine.deleteLater()
            app.processEvents()

    def test_qml_loads_and_renders_with_locations_and_media(self):
        QQuickStyle.setStyle('Basic')
        app = QGuiApplication.instance() or QGuiApplication([])
        load_fonts()
        with tempfile.TemporaryDirectory(dir=PROJECT_ROOT) as temp:
            controller = Controller(Mock(), Path(temp) / 'settings.json')
            controller._roots = [dict(name='Footage Archive', path='Z:/Footage'), dict(name='Camera Originals', path='Y:/Camera')]
            controller._rows = [dict(key='0', name='Camera A - Take 01', old='X:/Camera/C001.mov', target='Z:/Footage/C001.mov', status='Match', thumbnail='', previewLabel='No preview available')]
            preview = Path('qa-artifacts/live/verified-thumbnail.jpg').resolve()
            if preview.exists():
                controller._rows[0].update(thumbnail=preview.as_uri(), previewLabel='Generated QA footage')
            controller._rows.extend([
                dict(key='1', name='Interview - Camera B', old='X:/Card02/C002.mov', target='', status='Choose duplicate', thumbnail='', previewLabel='Choose a source to preview'),
                dict(key='2', name='Location audio.wav', old='X:/Sound/Location audio.wav', target='', status='Not found', thumbnail='', previewLabel='No preview available')
            ])
            controller._phase = 'Complete'
            controller._status = '3 missing clips · 1 match · 1 duplicate · 1 not found'
            controller._done, controller._total = 3, 3
            controller.rootsChanged.emit()
            controller.rowsChanged.emit()
            engine = QQmlApplicationEngine()
            warnings = []
            engine.warnings.connect(lambda errors: warnings.extend(e.toString() for e in errors))
            engine.rootContext().setContextProperty('backend', controller)
            engine.load(QUrl.fromLocalFile(str(Path('Main.qml').resolve())))
            self.assertTrue(engine.rootObjects(), '\n'.join(warnings))
            for _ in range(12):
                app.processEvents()
            loading = QEventLoop()
            QTimer.singleShot(250, loading.quit)
            loading.exec()
            root = engine.rootObjects()[0]
            image = root.grabWindow()
            self.assertFalse(image.isNull())
            (PROJECT_ROOT / 'qa-artifacts').mkdir(exist_ok=True)
            image.save(str(PROJECT_ROOT / 'qa-artifacts/ui-preview.png'))
            root.setWidth(1000)
            root.setHeight(620)
            for _ in range(8):
                app.processEvents()
            artifacts = Path('qa-artifacts')
            artifacts.mkdir(exist_ok=True)
            root.grabWindow().save(str(artifacts / 'ui-minimum.png'))
            self.assertFalse(warnings, '\n'.join(warnings))
            root.close()
            engine.deleteLater()
            app.processEvents()


if __name__ == '__main__':
    unittest.main()
