#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Validate a GridNova declarative plugin repository (stdlib only)."""
import hashlib, json, pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
errors = []
warned = []

def err(msg): errors.append(msg)

catalog_path = ROOT / 'catalog.json'
if not catalog_path.exists():
    print('ERROR catalog.json missing'); sys.exit(1)
try:
    catalog = json.loads(catalog_path.read_text(encoding='utf-8'))
except Exception as exc:
    print('ERROR catalog.json invalid JSON:', exc); sys.exit(1)
if catalog.get('schemaVersion') != 1: err('catalog.schemaVersion must be 1')
for key in ('id','name','repositories','plugins'):
    if key not in catalog: err(f'catalog missing {key}')
seen = set()
for plugin in catalog.get('plugins', []):
    pid = plugin.get('id','')
    ver = plugin.get('version','')
    if not pid or not ver: err('plugin missing id/version'); continue
    if (pid, ver) in seen: err(f'duplicate plugin {pid}@{ver}')
    seen.add((pid, ver))
    for key in ('name','summary','description','license','functionType','category','sizeBytes','sha256','paths','publisherKeyId','features','permissions','privacy'):
        if key not in plugin: err(f'{pid}@{ver} missing field {key}')
    paths = plugin.get('paths') or {}
    ver_dir = ROOT / 'plugins' / pid / ver
    if not ver_dir.is_dir(): err(f'{pid}@{ver}: version directory missing'); continue
    for logical in ('artifact','signature','publisher'):
        rel = paths.get(logical)
        if not rel: err(f'{pid}@{ver} missing paths.{logical}'); continue
        target = ROOT / rel
        if not target.is_file(): err(f'{pid}@{ver} missing {rel}')
    for name in ('manifest.json','flows.json','views.json','README.md'):
        if not (ver_dir / name).is_file(): err(f'{pid}@{ver} missing {name}')
    art = ROOT / str(paths.get('artifact',''))
    if art.is_file():
        data = art.read_bytes()
        if len(data) != plugin.get('sizeBytes'): err(f'{pid}@{ver} sizeBytes mismatch: catalog={plugin.get("sizeBytes")} actual={len(data)}')
        actual = hashlib.sha256(data).hexdigest()
        if actual != plugin.get('sha256'): err(f'{pid}@{ver} sha256 mismatch: catalog={plugin.get("sha256")} actual={actual}')
    mf = ver_dir / 'manifest.json'
    if mf.is_file():
        try:
            m = json.loads(mf.read_text(encoding='utf-8'))
            if m.get('id') != pid or m.get('version') != ver: err(f'{pid}@{ver} manifest identity mismatch')
            if m.get('schemaVersion') != 1: err(f'{pid}@{ver} manifest schemaVersion must be 1')
            if m.get('permissions', []) != plugin.get('permissions', []): err(f'{pid}@{ver} permissions differ between manifest and catalog')
            if m.get('features', []) != plugin.get('features', []): err(f'{pid}@{ver} features differ between manifest and catalog')
        except Exception as exc: err(f'{pid}@{ver} manifest invalid: {exc}')
    for p in (ROOT / 'plugins').rglob('*'):
        if p.is_file() and p.name in ('signing-key.json',): err(f'private signing material must not be committed: {p.relative_to(ROOT)}')

for rel in ('spec/schemas/plugin_manifest.schema.json','spec/schemas/plugin_flows.schema.json','spec/schemas/plugin_views.schema.json','spec/templates/school_plugin.template.json'):
    p = ROOT / rel
    if not p.is_file(): warned.append(f'missing recommended spec asset: {rel}')
    else:
        try: json.loads(p.read_text(encoding='utf-8'))
        except Exception as exc: err(f'{rel} invalid JSON: {exc}')

for w in warned: print('WARN', w)
for e in errors: print('ERROR', e)
if errors: print(f'FAILED {len(errors)} error(s)'); sys.exit(1)
print(f'OK catalog plugins={len(seen)} validated')
