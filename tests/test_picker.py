import os
os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
import base64
from pathlib import Path
import tempfile
from threading import Event
import unittest
from unittest.mock import Mock, patch

from PySide6.QtCore import QObject, QMetaObject, QUrl
from PySide6.QtGui import QGuiApplication, QImage
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtTest import QTest
from qt_app import Controller, project_preview
from standalone import project_entries


class PickerTests(unittest.TestCase):
    def setUp(self):
        self.names = ['Cut 12', 'Cut 2', 'Shared']
        self.attrs = {
            'Cut 2': dict(liveCollaborationMode='single_user', notes='golden hour', lastModifiedDate='2026-10-01T12:00:00+03:00'),
            'Cut 12': dict(liveCollaborationMode='single_user', lastModifiedDate='2026-10-01T11:00:00Z'),
            'Shared': dict(liveCollaborationMode='multi_user', lastModifiedDate='unknown')}
        self.entries = project_entries(self.names, ['Archive'], self.attrs)

    def test_folder_first_natural_order_and_timestamp(self):
        self.assertEqual([e['name'] for e in self.entries], ['Archive','Cut 2','Cut 12','Shared'])
        self.assertLess(self.entries[1]['modified'], self.entries[2]['modified'])
        self.assertFalse(self.entries[-1]['available'])
        self.assertEqual(self.entries[-1]['modified'], 0)

    def test_project_picker(self):
        QQuickStyle.setStyle('Basic')
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory() as tmp:
            controller = Controller(None, Path(tmp)/'settings.json')
            state = dict(location='Fixture', names=self.names, entries=self.entries, folders=['Archive'])
            controller.receive('projects',state)
            engine = QQmlApplicationEngine()
            warnings = []
            engine.warnings.connect(lambda errors: warnings.extend(e.toString() for e in errors))
            engine.rootContext().setContextProperty('backend',controller)
            engine.load(QUrl.fromLocalFile(str(Path(__file__).resolve().parents[1]/'Main.qml')))
            window = engine.rootObjects()[0]
            window.resize(1000,620)
            def find(name):
                return window.findChild(QObject,name)
            def click(name):
                self.assertTrue(QMetaObject.invokeMethod(find(name),'click'))
                QTest.qWait(30)
            click('chooseProjects')
            grid = find('projectItems')
            self.assertEqual(grid.property('count'),4)
            find('projectQuery').setProperty('text','GOLDEN')
            self.assertEqual(grid.property('count'),1)
            click('selectAllProjects')
            find('projectQuery').setProperty('text','')
            click('projectList')
            find('projectSort').setProperty('currentIndex',2)
            click('projectDirection')
            find('projectFilter').setProperty('currentIndex',1)
            self.assertEqual(grid.property('count'),1)
            click('useProjects')
            self.assertEqual(controller.selectedProjects,['Cut 2'])
            controller.receive('project_preview',('Cut 2',dict(source='fixture')))
            controller.receive('projects',dict(state,same=True))
            self.assertEqual(controller.selectedProjects,['Cut 2'])
            self.assertEqual(controller.projectPreview('Cut 2')['source'],'fixture')
            click('chooseProjects')
            click('projectGrid')
            click('selectAllProjects')
            click('useProjects')
            self.assertEqual(controller.selectedProjects,['Cut 2','Cut 12'])
            controller.receive('projects',dict(state,same=False))
            self.assertFalse(controller.selectedProjects)
            self.assertFalse(controller.projectPreview('Cut 2'))
            window.close()
            self.assertFalse(warnings,warnings)
            engine.deleteLater()
            QTest.qWait(20)

    def test_read_only_project_preview(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        project = Mock()
        project.GetTimelineCount.return_value = 1
        timeline = project.GetCurrentTimeline.return_value
        timeline.GetName.return_value = 'Cut'
        timeline.GetCurrentClipThumbnailImage.return_value = dict(
            width=4, height=3, data=base64.b64encode(bytes(36)))
        preview = project_preview(project,Event())
        self.assertTrue(preview['image'].startswith('data:image/jpeg;base64,'))
        self.assertEqual(preview['source'],'Timeline still')
        project.GetMediaPool.assert_not_called()

    def test_preview_samples_trimmed_timeline_source_before_pool(self):
        project = Mock()
        timeline = project.GetCurrentTimeline.return_value
        timeline.GetCurrentClipThumbnailImage.return_value = {}
        unrelated = timeline.GetCurrentVideoItem.return_value
        unrelated.GetDuration.return_value = 12
        unrelated.GetStart.return_value = 0
        item = Mock()
        item.GetStart.return_value = 100
        item.GetDuration.return_value = 50
        timeline.GetTrackCount.return_value = 1
        timeline.GetStartFrame.return_value = 0
        timeline.GetEndFrame.return_value = 250
        timeline.GetItemListInTrack.return_value = [unrelated, item]
        item.GetSourceStartFrame.return_value = 25
        item.GetSourceEndFrame.return_value = 76
        cancel = Event()
        with tempfile.TemporaryDirectory() as folder, patch('qt_app.file_thumbnail', return_value='still') as sample:
            path = Path(folder) / 'shot.mov'
            path.touch()
            item.GetMediaPoolItem.return_value.GetClipProperty.side_effect = {
                'File Path': str(path), 'FPS': '25'}.__getitem__
            preview = project_preview(project, cancel)
            sample.assert_called_once_with(str(path), cancel, 2.0)
        self.assertEqual(preview['source'], 'Timeline source')
        project.GetMediaPool.assert_not_called()

    def test_preview_leaves_projects_without_an_edit_unillustrated(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        project = Mock()
        timeline = project.GetCurrentTimeline.return_value
        timeline.GetCurrentClipThumbnailImage.return_value = {}
        timeline.GetCurrentVideoItem.return_value = None
        preview = project_preview(project, Event())
        self.assertFalse(preview['image'])
        project.GetMediaPool.assert_not_called()

    def test_project_covers_survive_restart_and_stay_scoped_to_project(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            photo = root / 'cover.png'
            image = QImage(640, 360, QImage.Format_RGB32)
            image.fill(0x123456)
            self.assertTrue(image.save(str(photo)))
            config = root / 'settings.json'
            state = dict(names=['Cut'], entries=[dict(name='Cut', available=True, modified=0, coverKey='library-a-cut')])
            first = Controller(None, config, monitor=False)
            first.receive('projects', state)
            self.assertEqual(first.chooseProjectCover('Cut', QUrl.fromLocalFile(str(photo))), '')
            photo.unlink()
            second = Controller(None, config, monitor=False)
            second.receive('projects', state)
            self.assertTrue(second.projectPreview('Cut')['custom'])
            self.assertTrue(second.projectPreview('Cut')['image'].startswith('data:image/jpeg;base64,'))
            other = dict(state, entries=[dict(state['entries'][0], coverKey='library-b-cut')])
            second.receive('projects', other)
            self.assertFalse(second.projectPreview('Cut'))
            second.receive('projects', state)
            self.assertEqual(second.clearProjectCover('Cut'), '')
            self.assertFalse(second.projectPreview('Cut'))
