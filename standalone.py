"""Standalone Resolve library sessions. Only one project is loaded at a time."""
import os
import re
import json
from datetime import datetime
from pathlib import Path
import subprocess
import sys
import time

from relink_core import connect, RELINK_BATCH_SIZE, relink_destination
from resolve_bridge import Session


def default_path():
    return Path(sys.executable).parent / 'standalone-default.txt'


def preference(config):
    override = config.with_name('standalone.txt')
    try:
        default = default_path().read_text('ascii').strip()
    except FileNotFoundError:
        default = '1'
    try:
        value, _, source = override.read_text('ascii').strip().partition(':')
        if source == default and value in ('0', '1'):
            return value == '1'
    except FileNotFoundError:
        pass
    return default.startswith('1')


def set_preference(config, enabled):
    path = config.with_name('standalone.txt')
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        default = default_path().read_text('ascii').strip()
    except FileNotFoundError:
        default = '1'
    tmp = path.with_suffix('.tmp')
    tmp.write_text(f'{int(enabled)}:{default}', encoding='ascii')
    tmp.replace(path)


def running():
    result = subprocess.run([str(Path(os.environ['SystemRoot'])/'System32/tasklist.exe'),
                             '/FI', 'IMAGENAME eq Resolve.exe', '/FO', 'CSV', '/NH'],
                            capture_output=True, check=True, timeout=10,
                            creationflags=subprocess.CREATE_NO_WINDOW)
    return b'resolve.exe' in result.stdout.lower()


def launch():
    exe = Path(os.environ.get('RESOLVE_SCRIPT_LIB') or
               r'C:\Program Files\Blackmagic Design\DaVinci Resolve\fusionscript.dll').with_name('Resolve.exe')
    if not exe.is_file():
        raise RuntimeError('Start Resolve Studio manually and enable local scripting.')
    env = {k: v for k, v in os.environ.items() if not k.startswith(('QT_', 'QML', '_PYI_'))}
    if getattr(sys, 'frozen', False):
        import ctypes
        ctypes.windll.kernel32.SetDllDirectoryW(None)
    try:
        return subprocess.Popen([str(exe)], cwd=exe.parent, env=env)
    finally:
        if getattr(sys, 'frozen', False):
            ctypes.windll.kernel32.SetDllDirectoryW(sys._MEIPASS)


def idle(manager):
    project = manager.GetCurrentProject()
    if not project:
        return True
    if project.GetName() != 'Untitled Project' or project.GetTimelineCount() != 0:
        return False
    root = project.GetMediaPool().GetRootFolder()
    return root.GetClipList() == [] and root.GetSubFolderList() == []


def location(manager):
    db = manager.GetCurrentDatabase()
    if not db or not db.get('DbName'):
        raise RuntimeError('Resolve did not identify the project library.')
    return (db['DbName'], db.get('DbType'), db.get('IpAddress'), manager.GetCurrentFolder())


def sources(session):
    rows = session.request({'command': 'inventory', 'scope': 'project'})
    by_id = {}
    for row in rows:
        uid = session.clips[row['key']][0].GetUniqueId()
        if not uid or uid in by_id:
            raise RuntimeError('Resolve did not provide distinct clip IDs.')
        by_id[uid] = row
    return by_id


def project_date(value):
    try:
        date = datetime.fromisoformat(value).astimezone()
        return date.timestamp(), date.strftime('%b %d, %Y  %H:%M')
    except (ValueError, TypeError, OSError, OverflowError):
        return 0, ''


def project_entries(names, folders, attributes):
    def natural(name):
        return [int(v) if v.isdecimal() else v.casefold() for v in re.split(r'(\d+)', name)]
    entries = []
    for folder, group in ((True, folders), (False, names)):
        for name in sorted(group, key=natural):
            info = {} if folder else attributes.get(name, {})
            modified, edited = project_date(info.get('lastModifiedDate'))
            created, added = project_date(info.get('creationDate'))
            entries.append(dict(name=name, folder=folder, rank=len(entries), modified=modified,
                                created=created, edited=edited, added=added, notes=info.get('notes') or '',
                                available=not folder and info.get('liveCollaborationMode') == 'single_user'))
    return entries


class Library:
    def __init__(self):
        self.folder = None
        self.names = []
        self.plan = {}
        self.targets = {}

    def connection(self, start=False):
        resolve = connect()
        if not resolve and start and not running():
            process = launch()
            deadline = time.monotonic() + 100
            while not resolve and process.poll() is None and time.monotonic() < deadline:
                time.sleep(1)
                resolve = connect()
        if not resolve:
            raise RuntimeError('Resolve is unavailable. Check local scripting in Resolve Studio and retry.')
        return resolve

    def browse(self, action, child=''):
        manager = self.connection(start=action == 'connect').GetProjectManager()
        if not idle(manager):
            raise RuntimeError('Save and close your active Resolve project. The queue needs to open and close projects one at a time.')
        if action != 'connect':
            self.check(manager)
            if action == 'parent':
                ok = manager.GotoParentFolder()
            else:
                ok = child in manager.GetFolderListInCurrentFolder() and manager.OpenFolder(child)
            if not ok:
                raise RuntimeError('Could not open that folder. Refresh the project list.')
        current = location(manager)
        names = sorted(manager.GetProjectListInCurrentFolder() or [], key=str.casefold)
        folders = sorted(manager.GetFolderListInCurrentFolder() or [], key=str.casefold)
        entries = project_entries(names, folders, manager.GetProjectAttributesInCurrentFolder() or {})
        for entry in entries:
            if entry['created']:
                entry['coverKey'] = json.dumps([*current, entry['name'], entry['created']])
        if location(manager) != current:
            raise RuntimeError('Library changed during refresh. Try again.')
        same = action == 'connect' and self.folder == current
        self.folder, self.names = current, names
        return dict(location=current[0] + ('  /  ' + current[-1] if current[-1] else ''),
                    parent=bool(current[-1]), names=names, folders=folders, entries=entries, same=same)

    def preview(self, name, capture):
        manager = self.connection().GetProjectManager()
        project = self.load(manager, name)
        try:
            return capture(project)
        finally:
            self.close(manager, project)

    def check(self, manager):
        if not self.folder or location(manager) != self.folder:
            raise RuntimeError('Project library or folder changed. Refresh the project list.')

    def load(self, manager, name):
        self.check(manager)
        if not idle(manager):
            raise RuntimeError('Another project is open. Save and close it so the queue can open the next project.')
        attrs = manager.GetProjectAttributesInCurrentFolder() or {}
        if name not in self.names or name not in attrs or attrs[name].get('liveCollaborationMode') != 'single_user':
            raise RuntimeError(f'{name} is unavailable or uses collaboration. Queue stopped.')
        project = manager.LoadProject(name)
        if not project or project.GetName() != name or not project.GetUniqueId():
            raise RuntimeError(f'Could not load {name}. Queue stopped.')
        self.verify(manager, project)
        return project

    def verify(self, manager, project):
        self.check(manager)
        current = manager.GetCurrentProject()
        if not current or current.GetUniqueId() != project.GetUniqueId():
            raise RuntimeError('Active project changed. Queue stopped.')
        if current.IsRenderingInProgress():
            raise RuntimeError('Resolve is rendering. Queue stopped.')

    def close(self, manager, project):
        self.verify(manager, project)
        if not manager.CloseProject(project):
            raise RuntimeError('Resolve could not close the queued project.')

    def scan(self, selected, emit, cancel, capture=None):
        self.plan.clear()
        self.targets.clear()
        resolve = self.connection()
        manager = resolve.GetProjectManager()
        rows = []
        for i, name in enumerate(selected):
            if cancel.is_set():
                return []
            emit('phase', ('Reading ' + name, i, len(selected)))
            project = self.load(manager, name)
            try:
                if capture and not cancel.is_set():
                    emit('project_preview', (name, capture(project)))
                for uid, row in sources(Session(resolve)).items():
                    key = str(len(rows))
                    self.plan[key] = (name, project.GetUniqueId(), uid, row['old'])
                    rows.append(dict(row, key=key, name=name + '  ·  ' + row['name'], project=name))
            finally:
                self.close(manager, project)
        return rows

    def remember(self, matches):
        for paths in matches.values():
            for path in paths:
                try:
                    info = os.stat(path)
                    self.targets[path] = (info.st_size, info.st_mtime_ns)
                except OSError:
                    pass

    def apply(self, rows, emit, cancel, backup=None):
        jobs = {}
        for index, row in enumerate(rows):
            if row['target']:
                name, pid, uid, old = self.plan[row['key']]
                jobs.setdefault(name, []).append((index, pid, uid, old, row['target']))
        resolve = self.connection()
        manager = resolve.GetProjectManager()
        total = sum(map(len, jobs.values()))
        done = saved = 0
        for name, items in jobs.items():
            if cancel.is_set():
                break
            emit('phase', ('Checking ' + name, done, total))
            project = self.load(manager, name)
            started = False
            try:
                session = Session(resolve)
                live = sources(session)
                groups = {}
                for index, pid, uid, old, target in items:
                    info = os.stat(target)
                    if (project.GetUniqueId() != pid or live.get(uid, {}).get('old') != old or
                            self.targets.get(target) != (info.st_size, info.st_mtime_ns)):
                        raise RuntimeError(f'{name} or its media changed. Search again.')
                    key = live[uid]['key']
                    groups.setdefault(relink_destination(target), []).append(dict(key=key, target=target))
                if cancel.is_set():
                    break
                if backup:
                    self.verify(manager, project)
                    path = Path(backup) / (name + '-' + time.strftime('%Y%m%d-%H%M%S') + '.drp')
                    if path.parent != Path(backup) or path.exists() or not manager.ExportProject(name, str(path)) or not path.stat().st_size:
                        raise RuntimeError('Backup failed. No relinks started for ' + name)
                for group in groups.values():
                    for start in range(0, len(group), RELINK_BATCH_SIZE):
                        batch = group[start:start + RELINK_BATCH_SIZE]
                        self.verify(manager, project)
                        started = True
                        results = session.request(dict(command='relink_batch', items=batch))
                        if any(results.get(item['key'], 'missing') is not None for item in batch):
                            raise RuntimeError('Some paths could not be verified.')
                self.verify(manager, project)
                if not manager.SaveProject():
                    raise RuntimeError('Resolve could not save the project.')
                started = False
                for index, *_ in items:
                    emit('relinked', (index, 'Relinked'))
                saved += 1
                done += len(items)
                emit('phase', ('Saved ' + name, done, total))
            except Exception as exc:
                if started:
                    raise RuntimeError(f'{name}: {exc} Stopped after changes. Check this project in Resolve.') from exc
                raise
            finally:
                if not started:
                    self.close(manager, project)
        emit('status', f'{done} verified relinks · {saved} projects saved' +
             (' · stopped before next project' if done < total else ''))
