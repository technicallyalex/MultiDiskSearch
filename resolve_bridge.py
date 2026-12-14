"""Resolve objects stay on the integration thread; Qt runs separately."""
import json
import os
import secrets
import socket
import subprocess
from pathlib import Path
from relink_core import collect, filename, relink_destination


def valid_auth(payload, expected):
    try:
        value = json.loads(payload).get('token')
        return isinstance(value, str) and secrets.compare_digest(value, expected)
    except (ValueError, AttributeError, TypeError):
        return False


class Session:
    def __init__(self, resolve, *, before_write=None):
        self.before_write = before_write
        self.resolve = resolve
        self.project = None
        self.clips = {}
        self.timeline_snapshot = None

    def timeline_sources(self, project):
        timeline = project.GetCurrentTimeline()
        if not timeline:
            raise RuntimeError('Open a timeline first, or choose Entire project.')
        sources = {}
        for track_type in ('video', 'audio'):
            for track in range(1, timeline.GetTrackCount(track_type) + 1):
                for item in timeline.GetItemListInTrack(track_type, track) or []:
                    clip = item.GetMediaPoolItem()
                    if not clip:
                        continue
                    props = clip.GetClipProperty() or {}
                    # Internal sources of nested timelines/multicam/compound items are not exposed reliably.
                    if not props.get('File Path'):
                        continue
                    sources[clip.GetUniqueId()] = clip
        signature = (timeline.GetUniqueId(), tuple(sorted((key, value.GetClipProperty('File Path'))
                     for key, value in sources.items())))
        return timeline, sources, signature

    def validate_timeline(self, project):
        if self.timeline_snapshot and self.timeline_sources(project)[2] != self.timeline_snapshot:
            raise RuntimeError('Timeline or its sources changed. Find missing media again.')

    def relink_batch(self, project, items):
        self.validate_timeline(project)
        folders = {relink_destination(item['target']) for item in items}
        if len(folders) != 1:
            raise ValueError('Relink batch must use a single destination folder.')

        outcomes = {}
        ready = []
        for item in items:
            key, target = item['key'], item['target']
            clip, original = self.clips[key]
            if filename(target) != filename(original) or not os.path.isfile(target):
                outcomes[key] = 'Matching source is no longer available.'
            else:
                try:
                    if clip.GetClipProperty('File Path') != original:
                        outcomes[key] = 'Source changed. Search again.'
                    else:
                        ready.append((key, target, clip, original))
                except Exception as error:
                    outcomes[key] = str(error) or 'Resolve could not read the clip path.'
        if not ready:
            return outcomes

        media_pool = project.GetMediaPool()
        folder = os.path.dirname(ready[0][1])

        def relink(clips):
            if self.before_write:
                try:
                    self.before_write()
                except (ValueError, OSError, RuntimeError) as error:
                    return str(error)
            try:
                media_pool.RelinkClips(clips, folder)
            except Exception as error:
                # Resolve may have applied some changes before reporting an error.
                return str(error)
            return ''

        batch_error = relink([clip for _, _, clip, _ in ready])
        verified_paths = {}
        for key, target, clip, original in ready:
            error = batch_error
            try:
                actual = clip.GetClipProperty('File Path')
                if len(ready) > 1 and actual == original and os.path.isfile(target):
                    error = relink([clip])
                    actual = clip.GetClipProperty('File Path')
            except Exception as path_error:
                outcomes[key] = str(path_error) or 'Resolve could not verify the clip path.'
                continue
            if actual and os.path.normcase(os.path.abspath(actual)) == os.path.normcase(os.path.abspath(target)):
                outcomes[key] = None
                if self.timeline_snapshot:
                    verified_paths[clip.GetUniqueId()] = actual
            else:
                outcomes[key] = error or 'Resolve did not confirm the target.'
        if verified_paths:
            identity, sources = self.timeline_snapshot
            self.timeline_snapshot = (identity, tuple((key, verified_paths.get(key, path)) for key, path in sources))
        return outcomes

    def request(self, message):
        command = message['command']
        current = self.resolve.GetProjectManager().GetCurrentProject()
        if not current:
            raise RuntimeError('Open a Resolve project first.')
        if command == 'inventory':
            self.project = current
            self.clips = {}
            self.timeline_snapshot = None
            scoped = message.get('scope') == 'timeline'
            timeline_name = ''
            if scoped:
                timeline, sources, self.timeline_snapshot = self.timeline_sources(current)
                timeline_name = timeline.GetName()
                inventory = sources.values()
            else:
                inventory = collect(current.GetMediaPool().GetRootFolder())
            rows = []
            for clip in inventory:
                props = clip.GetClipProperty() or {}
                path = props.get('File Path', '')
                if not path or os.path.isfile(path):
                    continue
                key = str(len(rows))
                self.clips[key] = (clip, path)
                rows.append(dict(key=key, name=props.get('Clip Name') or filename(path), old=path,
                                 target='', status='Searching', thumbnail='', previewLabel='No preview available'))
            return {'rows': rows, 'timeline': timeline_name} if message.get('with_context') else rows
        if not self.project or current.GetUniqueId() != self.project.GetUniqueId():
            raise RuntimeError('Project changed. Find missing media again.')
        if command == 'validate_scope':
            self.validate_timeline(current)
            return True
        if command == 'relink_batch':
            return self.relink_batch(current, message['items'])
        if command == 'relink':
            error = self.relink_batch(current, [message])[message['key']]
            if error:
                raise RuntimeError(error)
            return True
        clip, original = self.clips[message['key']]
        if command == 'thumbnail':
            # Export does not move the playhead or import replacement footage.
            try:
                method = getattr(clip, 'ExportFrame', None)
                result = method(0, {'outputType': 'encodedString', 'encodedImageFormat': 'jpg', 'maxDimension': 320}) if callable(method) else {}
                if result and result.get('success') and result.get('data'):
                    return 'data:image/jpeg;base64,' + result['data']
            except Exception:
                pass
            return ''
        raise ValueError('Unknown command')


def frontend_command(directory, port):
    directory = Path(directory)
    executable = directory / 'MultiDiskSearch.exe'
    if executable.is_file():
        return [str(executable), str(port)]
    runtime = directory / '.venv/Scripts/pythonw.exe'
    if runtime.is_file():
        return [str(runtime), str(directory / 'qt_app.py'), str(port)]
    raise RuntimeError('The application runtime is missing. Reinstall MultiDiskSearch.')


def serve(resolve, directory):
    directory = Path(directory)
    session = Session(resolve)
    token = secrets.token_hex(32)
    with socket.socket() as listener:
        listener.bind(('127.0.0.1', 0))
        listener.listen(1)
        listener.settimeout(0.5)
        env = os.environ.copy()
        env['MDS_TOKEN'] = token
        for key in ('QT_PLUGIN_PATH', 'QT_QPA_PLATFORM_PLUGIN_PATH', 'QML2_IMPORT_PATH', 'PYTHONHOME', 'PYTHONPATH'):
            env.pop(key, None)
        logdir = Path(os.environ['APPDATA']) / 'MultiDiskSearch'
        logdir.mkdir(parents=True, exist_ok=True)
        with (logdir / 'qt.log').open('w', encoding='utf-8') as log:
            process = subprocess.Popen(frontend_command(directory, listener.getsockname()[1]), env=env, stdout=log, stderr=log)
            while process.poll() is None:
                try:
                    connection, _ = listener.accept()
                except socket.timeout:
                    continue
                with connection:
                    connection.settimeout(5)
                    stream = connection.makefile('rwb')
                    try:
                        first = stream.readline(65536)
                    except OSError:
                        stream.close()
                        continue
                    if not valid_auth(first, token):
                        stream.close()
                        continue
                    connection.settimeout(None)
                    while process.poll() is None:
                        line = stream.readline(1048576)
                        if not line:
                            break
                        try:
                            response = {'result': session.request(json.loads(line))}
                        except Exception as error:
                            response = {'error': str(error)}
                        stream.write((json.dumps(response) + '\n').encode())
                        stream.flush()
                    stream.close()
            if process.returncode:
                raise RuntimeError('Qt Quick could not start. See ' + str(logdir / 'qt.log'))
