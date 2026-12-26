"""Create an isolated working copy and restore rehearsal; never modify the source."""
import hashlib
import json
from pathlib import Path
import sqlite3
import sys

source, target = map(Path, sys.argv[1:3])
assert source.resolve() != target.resolve()
assert not target.exists(), 'Refusing to overwrite an existing database'
target.parent.mkdir(parents=True, exist_ok=True)
with sqlite3.connect(source.resolve().as_uri() + '?mode=ro', uri=True) as original:
    with sqlite3.connect(target) as working:
        original.backup(working)
    restored_path = target.with_name('restore-rehearsal.sqlite3')
    assert not restored_path.exists()
    with sqlite3.connect(restored_path) as restored:
        original.backup(restored)
        assert restored.execute('PRAGMA integrity_check').fetchall() == [('ok',)]
        assert not restored.execute('PRAGMA foreign_key_check').fetchall()
        # Hash complete table contents without logging any personal information.
        tables = [r[0] for r in original.execute("select name from sqlite_master where type='table' order by name")]
        for table in tables:
            quoted = '"' + table.replace('"','""') + '"'
            assert original.execute('select * from ' + quoted + ' order by rowid').fetchall() == restored.execute('select * from ' + quoted + ' order by rowid').fetchall(), table
        counts = {t: original.execute('select count(*) from '+t).fetchone()[0] for t in ['users','challenges','user_readings','verses']}
    report = {'source_sha256': hashlib.sha256(source.read_bytes()).hexdigest(), 'restored_all_tables_equal': True, 'integrity': 'ok', 'foreign_key_violations': 0, 'counts': counts}
    (target.parent.parent.parent / 'backup-report.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report))
