"""Snapshot tracked and nonignored candidate source without secrets or local data."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

out = Path(sys.argv[1])
paths = subprocess.check_output(['git', 'ls-files', '-co', '--exclude-standard', '-z']).decode().split('\0')
manifest = {}
for name in sorted(set(paths)):
    if not name:
        continue
    p = Path(name)
    if p.parts[0] in {'.git', '.agents', '.codex', 'tmp', 'log', 'storage', 'node_modules', '.env'}:
        continue
    if name.startswith(('.kamal/secrets', 'config/credentials')) or p.suffix in {'.key', '.sqlite3'}:
        continue
    if "__pycache__" in p.parts or p.suffix == ".pyc":
        continue
    if not p.is_file() or p.is_symlink():
        continue
    dest = out / p
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(p, dest)
    manifest[name] = hashlib.sha256(p.read_bytes()).hexdigest()
(out.parent / 'source-manifest.json').write_text(json.dumps(manifest, indent=2))
print('Candidate source manifest:', hashlib.sha256(json.dumps(manifest, sort_keys=True).encode()).hexdigest())
