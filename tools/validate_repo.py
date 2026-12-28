#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Validate a GridNova declarative plugin repository (stdlib only)."""
import hashlib, json, pathlib, re, sys, zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
errors = []
warned = []

def err(msg): errors.append(msg)

TAG_RE = re.compile(r'^[a-z0-9][a-z0-9._-]{0,31}$')
SEMVER_RE = re.compile(r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$')
RANGE_RE = re.compile(r'^[0-9A-Za-z.*<>=^~xX -]{1,80}$')

catalog_path = ROOT / 'catalog.json'
if not catalog_path.exists():
    print('ERROR catalog.json missing'); sys.exit(1)
try:
    catalog = json.loads(catalog_path.read_text(encoding='utf-8'))
except Exception as exc:
    print('ERROR catalog.json invalid JSON:', exc); sys.exit(1)
if catalog.get('schemaVersion') != 1: err('catalog.schemaVersion must be 1')
if catalog.get('standardVersion') != 'gridnova-plugin-catalog@2': err('catalog.standardVersion must be gridnova-plugin-catalog@2')
for key in ('id','name','repositories','plugins'):
    if key not in catalog: err(f'catalog missing {key}')
seen = set()
active_versions = {}
for plugin in catalog.get('plugins', []):
    pid = plugin.get('id','')
    ver = plugin.get('version','')
    if not pid or not ver: err('plugin missing id/version'); continue
    if (pid, ver) in seen: err(f'duplicate plugin {pid}@{ver}')
    seen.add((pid, ver))
    if pid in active_versions and active_versions[pid] != ver:
        err(f'{pid} catalog must list exactly one active version')
    active_versions[pid] = ver
    if not SEMVER_RE.fullmatch(ver): err(f'{pid}@{ver} version must be SemVer')
    for key in ('name','summary','description','license','functionType','category','sizeBytes','sha256','paths','publisherKeyId','features','permissions','privacy','tags','hostRange','supportedAppVersions','channel'):
        if key not in plugin: err(f'{pid}@{ver} missing field {key}')
    tags = plugin.get('tags')
    if not isinstance(tags, list) or not (1 <= len(tags) <= 12):
        err(f'{pid}@{ver} tags must be 1..12 strings')
    else:
        if len(set(tags)) != len(tags): err(f'{pid}@{ver} tags must be unique')
        for tag in tags:
            if not isinstance(tag, str) or not TAG_RE.fullmatch(tag): err(f'{pid}@{ver} invalid tag: {tag!r}')
        if 'gridnova.campus.plugin' not in tags: err(f'{pid}@{ver} tags must include gridnova.campus.plugin')
    for key in ('hostRange','supportedAppVersions'):
        value = plugin.get(key)
        if not isinstance(value, str) or not RANGE_RE.fullmatch(value): err(f'{pid}@{ver} invalid {key}')
    if plugin.get('channel') not in ('stable','beta','experimental'):
        err(f'{pid}@{ver} channel must be stable/beta/experimental')
    paths = plugin.get('paths') or {}
    ver_dir = next(
        (c for c in (ROOT / 'plugins' / pid / ver, ROOT / 'plugins-v2' / pid / ver) if c.is_dir()),
        None,
    )
    if ver_dir is None: err(f'{pid}@{ver}: version directory missing'); continue
    for logical in ('artifact','signature','publisher'):
        rel = paths.get(logical)
        if not rel: err(f'{pid}@{ver} missing paths.{logical}'); continue
        if not (ROOT / rel).is_file(): err(f'{pid}@{ver} missing {rel}')
    for name in ('manifest.json','flows.json','views.json','README.md'):
        if not (ver_dir / name).is_file(): err(f'{pid}@{ver} missing {name}')
    art = ROOT / str(paths.get('artifact',''))
    if art.is_file():
        data = art.read_bytes()
        if len(data) != plugin.get('sizeBytes'): err(f'{pid}@{ver} sizeBytes mismatch')
        actual = hashlib.sha256(data).hexdigest()
        if actual != plugin.get('sha256'): err(f'{pid}@{ver} sha256 mismatch')
    bundle = ver_dir / 'plugin.gnplugin.zip'
    if not bundle.is_file():
        err(f'{pid}@{ver}: offline signed bundle plugin.gnplugin.zip missing')
    else:
        try:
            with zipfile.ZipFile(bundle) as z:
                names = set(z.namelist())
                expected = {'plugin.gnplugin','plugin.sig.json','publisher.json','README.md'}
                if names != expected:
                    err(f'{pid}@{ver}: bundle entries mismatch {sorted(names)}')
                for name in expected & names:
                    if z.read(name) != (ver_dir / name).read_bytes():
                        err(f'{pid}@{ver}: bundle entry differs from disk: {name}')
        except Exception as exc:
            err(f'{pid}@{ver}: bundle invalid: {exc}')
    mf = ver_dir / 'manifest.json'
    if mf.is_file():
        try:
            m = json.loads(mf.read_text(encoding='utf-8'))
            if m.get('id') != pid or m.get('version') != ver: err(f'{pid}@{ver} manifest identity mismatch')
            if m.get('schemaVersion') not in (1, 2): err(f'{pid}@{ver} manifest schemaVersion must be 1 or 2')
            if m.get('permissions', []) != plugin.get('permissions', []): err(f'{pid}@{ver} permissions differ from manifest')
            if m.get('features', []) != plugin.get('features', []): err(f'{pid}@{ver} features differ from manifest')
            if m.get('hostRange') != plugin.get('hostRange'): err(f'{pid}@{ver} hostRange differs from manifest')
        except Exception as exc: err(f'{pid}@{ver} manifest invalid: {exc}')

for tree in ('plugins', 'plugins-v2'):
    for p in (ROOT / tree).rglob('*'):
        if p.is_file() and p.name == 'signing-key.json':
            err(f'private signing material must not be committed: {p.relative_to(ROOT)}')
for rel in ('spec/schemas/plugin_manifest.schema.json','spec/schemas/plugin_flows.schema.json','spec/schemas/plugin_views.schema.json','spec/schemas/plugin_catalog.schema.json','spec/templates/school_plugin.template.json'):
    p = ROOT / rel
    if not p.is_file(): warned.append(f'missing recommended spec asset: {rel}')
    else:
        try: json.loads(p.read_text(encoding='utf-8'))
        except Exception as exc: err(f'{rel} invalid JSON: {exc}')

for w in warned: print('WARN', w)
for e in errors: print('ERROR', e)
if errors: print(f'FAILED {len(errors)} error(s)'); sys.exit(1)
print(f'OK catalog plugins={len(seen)} validated')
