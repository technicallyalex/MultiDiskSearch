"""MultiDiskSearch command-line client and local stdio MCP server."""
import argparse
from contextlib import redirect_stdout
import hashlib
import importlib
import json
import os
from pathlib import Path
import socket
import sqlite3
import sys
from threading import Event

from relink_core import RELINK_BATCH_SIZE, filename, rank_sources, relink_destination
from resolve_bridge import Session
from search_engine import search, search_index_first
import mcp_access
from version import VERSION


SCOPES = ('project', 'timeline')
METHODS = ('direct', 'index', 'index_first')
PROTOCOLS = ('2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05')


def connect_resolve():
    modules = (Path(os.environ.get('PROGRAMDATA', 'C:/ProgramData')) /
               'Blackmagic Design/DaVinci Resolve/Support/Developer/Scripting/Modules')
    if not (modules / 'DaVinciResolveScript.py').is_file():
        raise RuntimeError('The Resolve scripting module was not found.')
    sys.path.insert(0, str(modules))
    try:
        with redirect_stdout(sys.stderr):
            resolve = importlib.import_module('DaVinciResolveScript').scriptapp('Resolve')
    except ImportError as error:
        raise RuntimeError('Could not load Resolve scripting: ' + str(error)) from error
    finally:
        sys.path.remove(str(modules))
    if not resolve:
        raise RuntimeError('Could not connect to Resolve. Run on the Resolve host with local scripting available.')
    return resolve


def dump(value):
    return json.dumps(value, ensure_ascii=True, sort_keys=True)


READ_ONLY = ("MultiDiskSearch MCP is read-only. Project relinking is blocked. "
             "Report the matches and explain the restriction to the user. "
             "Do not change permissions or use another tool to bypass this restriction.")


class Headless:
    def __init__(self, config, connect=connect_resolve, *, allow_apply=False):
        self.config = Path(config)
        self.connect = connect
        self.allow_apply = allow_apply
        self.mcp = False

    def can_apply(self):
        if not self.allow_apply:
            return False
        if not self.mcp:
            return True
        try:
            return mcp_access.writes_permitted(self.settings())
        except (ValueError, OSError):
            return False

    def require_write(self):
        if not self.can_apply():
            raise ValueError(READ_ONLY)

    def settings(self):
        try:
            settings = json.loads(self.config.read_text(encoding='utf-8-sig'))
        except FileNotFoundError:
            settings = {}
        if not isinstance(settings, dict):
            raise ValueError('Invalid saved settings.')
        roots = settings.get('roots', [])
        if not isinstance(roots, list) or any(not isinstance(p, str) or not os.path.isabs(p) for p in roots):
            raise ValueError('Saved search locations must be absolute paths.')
        return settings

    def identity(self):
        result = {'host': socket.gethostname(), 'version': VERSION,
                  'saved_locations': len(self.settings().get('roots', [])),
                  'apply_enabled': self.can_apply()}
        if self.mcp:
            result['project_access'] = 'relink' if result['apply_enabled'] else 'read-only'
            result['instructions'] = ('Get user approval before relinking.' if result['apply_enabled'] else READ_ONLY)
        try:
            resolve = self.connect()
        except RuntimeError as error:
            return dict(result, resolve_connected=False, error=str(error))
        project = resolve.GetProjectManager().GetCurrentProject()
        return dict(result, resolve_connected=True, resolve_version=resolve.GetVersionString(),
                    project={'id': project.GetUniqueId(), 'name': project.GetName()} if project else None)

    def snapshot(self, scope, session=None):
        if scope not in SCOPES:
            raise ValueError('Scope must be project or timeline.')
        session = session or Session(self.connect())
        inventory = session.request(dict(command='inventory', scope=scope, with_context=True))
        project = session.project
        identity = {'host': socket.gethostname(), 'project': project.GetName(),
                    'project_id': project.GetUniqueId(), 'scope': scope,
                    'timeline': inventory['timeline'] or None,
                    'timeline_id': session.timeline_snapshot[0] if session.timeline_snapshot else None}
        clips = [{'key': row['key'], 'name': row['name'], 'original_path': row['old'],
                  'clip_id': session.clips[row['key']][0].GetUniqueId()}
                 for row in inventory['rows']]
        return session, dict(identity, clips=clips)

    def inventory(self, scope='project'):
        return self.snapshot(scope)[1]

    def search(self, scope='project', method='direct'):
        return self.find_plan(scope, method)[1]

    def find_plan(self, scope, method):
        if method not in METHODS:
            raise ValueError('Method must be direct, index or index_first.')
        settings = self.settings()
        roots = settings.get('roots', [])
        if not roots:
            raise ValueError('Configure saved search locations in MultiDiskSearch first.')
        session, inventory = self.snapshot(scope)
        names = {filename(row['original_path']) for row in inventory['clips']}
        index = settings.get('index_folder') or str(self.config.parent / 'Index')
        workers = settings.get('worker_limit', 0)
        workers = workers if type(workers) is int and 0 <= workers <= 8 else 0
        locations = {}
        update = locations.__setitem__
        matches, notes, stopped, live_names = {}, [], False, set()
        if names and method == 'index_first':
            matches, notes, stopped, live_names = search_index_first(
                roots, names, Event(), index_folder=index, workers=workers, update=update, readonly_index=True)
        elif names:
            try:
                matches, notes, stopped = search(
                    roots, names, Event(), index_folder=index if method == 'index' else None,
                    indexed=method == 'index', workers=workers, update=update, readonly_index=True)
            except sqlite3.Error:
                if method != 'index':
                    raise
                notes = ['The saved index is unavailable. Search drives directly.']
            if method == 'direct' and not notes:
                live_names = names
        if stopped:
            raise RuntimeError('Search stopped before it could produce a plan.')
        rows = []
        for clip in inventory['clips']:
            name = filename(clip['original_path'])
            candidates = []
            for score, path in rank_sources(clip['original_path'], matches.get(name, ())):
                try:
                    info = os.stat(path)
                except OSError:
                    notes = sorted(set(notes) | {'A candidate became unavailable during search.'})
                    continue
                candidates.append({'path': path, 'matching_parent_folders': score, 'bytes': info.st_size,
                                   'modified_ns': info.st_mtime_ns, 'file_id': info.st_ino})
            limited = name not in live_names
            status = ('review' if len(candidates) > 1 else 'matched' if candidates else
                      'coverage_limited' if limited else 'missing')
            rows.append(dict(clip, status=status, coverage_limited=limited, candidates=candidates))
        plan = dict(inventory, clips=rows, method=method, roots=roots,
                    coverage_notes=sorted(notes), location_coverage=locations)
        # Status counters and elapsed scan details may vary between otherwise identical searches.
        evidence = {key: value for key, value in plan.items() if key != 'location_coverage'}
        plan['plan_id'] = hashlib.sha256(dump(evidence).encode()).hexdigest()
        return session, plan

    def apply(self, scope, method, plan_id, selections, confirm):
        if not self.allow_apply:
            raise ValueError('Apply is unavailable. Start MultiDiskSearch CLI with --allow-apply to enable it.')
        self.require_write()
        if confirm is not True or not isinstance(selections, dict) or not selections:
            raise ValueError('Apply requires confirm=true and explicit clip-to-path selections.')
        session, plan = self.find_plan(scope, method)
        if not plan['project_id'] or (scope == 'timeline' and not plan['timeline_id']):
            raise ValueError('Could not verify the project or timeline identity.')
        if plan_id != plan['plan_id']:
            raise ValueError('Relink plan is stale. Search again and review the new results.')
        folders = {}
        rows = {row['key']: row for row in plan['clips']}
        for key, target in selections.items():
            candidate = next((c for c in rows.get(key, {}).get('candidates', ()) if c['path'] == target), None)
            if not candidate:
                raise ValueError('Every selected path must be an exact candidate in the plan.')
            folders.setdefault(relink_destination(target), []).append((key, candidate))
        # Recheck the entire inventory before the first write, then let Session verify
        # the active project, timeline, and original source for each native batch.
        fresh, inventory = self.snapshot(scope, Session(session.resolve, before_write=self.require_write))
        for field in ('host', 'project', 'project_id', 'scope', 'timeline', 'timeline_id'):
            if plan[field] != inventory[field]:
                raise ValueError('Relink plan is stale. Resolve scope changed.')
        current = {row['key']: row for row in inventory['clips']}
        if len(current) != len(rows) or any(current.get(key) != {
            field: row[field] for field in ('key', 'name', 'original_path', 'clip_id')
        } for key, row in rows.items()):
            raise ValueError('Relink plan is stale. Resolve sources changed.')
        session = fresh
        results = []
        for folder in folders.values():
            for start in range(0, len(folder), RELINK_BATCH_SIZE):
                batch = []
                for key, candidate in folder[start:start + RELINK_BATCH_SIZE]:
                    path = candidate['path']
                    try:
                        info = os.stat(path)
                        unchanged = (info.st_size, info.st_mtime_ns, info.st_ino) == (
                            candidate['bytes'], candidate['modified_ns'], candidate['file_id'])
                    except OSError:
                        unchanged = False
                    if unchanged:
                        batch.append({'key': key, 'target': path})
                    else:
                        results.append({'key': key, 'status': 'failed', 'error': 'Candidate changed. Search again.'})
                if not batch:
                    continue
                try:
                    outcomes = session.request(dict(command='relink_batch', items=batch))
                except RuntimeError as error:
                    outcomes = dict.fromkeys((item['key'] for item in batch), str(error))
                for item in batch:
                    key = item['key']
                    error = outcomes.get(key, 'Resolve did not return a relink result.')
                    results.append({'key': key, 'status': 'failed', 'error': error} if error is not None else
                                   {'key': key, 'status': 'relinked', 'path': item['target']})
        return {'plan_id': plan_id, 'clips': results, 'saved': False}


def tool_catalog():
    scope = {'type': 'string', 'enum': list(SCOPES)}
    method = {'type': 'string', 'enum': list(METHODS)}
    return {
        'identity': ('Identify this host, Resolve and the active project.', {}, []),
        'inventory': ('List missing clips in the active project or timeline.', {'scope': scope}, []),
        'search': ('Dry run using saved roots. Return coverage, duplicate candidates and a relink plan.',
                   {'scope': scope, 'method': method}, []),
        'apply': ('Relink explicitly selected paths from a fresh plan. Never saves the project.',
                  {'scope': scope, 'method': method, 'plan_id': {'type': 'string'},
                   'selections': {'type': 'object', 'additionalProperties': {'type': 'string'}},
                   'confirm': {'const': True}}, ['scope', 'method', 'plan_id', 'selections', 'confirm']),
    }


def serve_stdio(tool, source, sink):
    catalog = tool_catalog()
    tool.mcp = True
    protocol = None
    ready = False
    for line in source:
        request_id = None
        result = None
        error = None
        try:
            request = json.loads(line)
            if not isinstance(request, dict) or request.get('jsonrpc') != '2.0' or not isinstance(request.get('method'), str):
                error = (-32600, 'Invalid Request')
            else:
                method = request['method']
                params = request.get('params', {})
                request_id = request.get('id')
                if 'id' not in request:
                    if method == 'notifications/initialized' and protocol:
                        ready = True
                    continue
                if not isinstance(params, dict):
                    error = (-32602, 'Invalid params')
                elif method == 'initialize' and not protocol:
                    requested = params.get('protocolVersion')
                    protocol = requested if requested in PROTOCOLS else PROTOCOLS[0]
                    result = {'protocolVersion': protocol, 'capabilities': {'tools': {}},
                              'instructions': ('Check identity for current project access. If read-only, report matches only. '
                                               'Never bypass restrictions or change permissions. Ask before relinking.'),
                              'serverInfo': {'name': 'MultiDiskSearch', 'version': VERSION}}
                elif method == 'ping':
                    result = {}
                elif not ready:
                    error = (-32002, 'Server not initialized')
                elif method == 'tools/list':
                    writable = tool.can_apply()
                    result = {'tools': [
                        {'name': name, 'description': desc,
                         'inputSchema': {'type': 'object', 'properties': fields, 'required': required,
                                         'additionalProperties': False},
                         'annotations': {'readOnlyHint': name != 'apply'}}
                        for name, (desc, fields, required) in catalog.items() if name != 'apply' or writable]}
                elif method == 'tools/call':
                    name = params.get('name')
                    args = params.get('arguments', {})
                    if not isinstance(name, str) or name not in catalog or not isinstance(args, dict):
                        error = (-32602, 'Unknown tool or invalid arguments')
                    else:
                        try:
                            if not mcp_access.permitted(tool.settings()):
                                raise ValueError('MCP access is off. Tell the user and stop. Do not bypass this setting.')
                            if name == 'apply':
                                tool.require_write()
                            value = getattr(tool, name)(**args)
                            result = {'content': [{'type': 'text', 'text': dump(value)}], 'isError': False}
                            if protocol in PROTOCOLS[:2]:
                                result['structuredContent'] = value
                        except (TypeError, ValueError, RuntimeError, OSError, sqlite3.Error) as exc:
                            result = {'content': [{'type': 'text', 'text': str(exc)}], 'isError': True}
                else:
                    error = (-32601, 'Method not found')
        except json.JSONDecodeError:
            error = (-32700, 'Parse error')
        response = {'jsonrpc': '2.0', 'id': request_id}
        if error:
            response['error'] = {'code': error[0], 'message': error[1]}
        else:
            response['result'] = result
        print(dump(response), file=sink, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', action='version', version=VERSION)
    parser.add_argument('--settings', type=Path, help='Custom settings for direct CLI commands only.')
    parser.add_argument('--allow-apply', action='store_true', help='Enable explicit relink mutations.')
    parser.add_argument('command', choices=['mcp', *tool_catalog()])
    parser.add_argument('--input', type=Path, help='UTF-8 JSON file with arguments for a CLI command.')
    args = parser.parse_args()
    if args.command == 'mcp' and args.settings is not None:
        parser.error('MCP always uses the app settings. Remove --settings.')
    config = args.settings or Path(os.environ.get('APPDATA', Path.home())) / 'MultiDiskSearch/settings.json'
    tool = Headless(config, allow_apply=args.allow_apply)
    if args.command == 'mcp':
        if args.input:
            parser.error('--input is only for CLI commands')
        sys.stdin.reconfigure(encoding='utf-8')
        sys.stdout.reconfigure(encoding='utf-8')
        serve_stdio(tool, sys.stdin, sys.stdout)
        return 0
    try:
        values = json.loads(args.input.read_text(encoding='utf-8-sig')) if args.input else {}
        print(dump(getattr(tool, args.command)(**values)))
    except (TypeError, ValueError, RuntimeError, OSError, sqlite3.Error) as error:
        print(dump({'error': str(error)}), file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
