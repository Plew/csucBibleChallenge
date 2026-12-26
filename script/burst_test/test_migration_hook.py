"""Regression test: a failed migration must abort the hook without success output."""
import os
from pathlib import Path
import subprocess
import tempfile

hook = Path('.kamal/hooks/pre-deploy').resolve()
with tempfile.TemporaryDirectory() as directory:
    binary = Path(directory) / 'bin' / 'kamal'
    binary.parent.mkdir()
    binary.write_text('#!/bin/bash\nexit 42\n')
    binary.chmod(0o755)
    env = {**os.environ, 'PATH': f'{binary.parent}:{os.environ["PATH"]}',
           'KAMAL_VERSION': 'test-release', 'KAMAL_DESTINATION': 'staging'}
    result = subprocess.run(['bash', str(hook)], cwd=directory, env=env, capture_output=True, text=True)
    assert result.returncode == 42 and 'completed' not in result.stdout
    binary.write_text('#!/bin/bash\nprintf "%s\\n" "$@"\n')
    result = subprocess.run(['bash', str(hook)], cwd=directory, env=env, capture_output=True, text=True)
    assert result.returncode == 0
    assert '--version=test-release' in result.stdout and '--destination\nstaging' in result.stdout
    env.pop('KAMAL_VERSION')
    result = subprocess.run(['bash', str(hook)], cwd=directory, env=env, capture_output=True, text=True)
    assert result.returncode != 0 and 'completed' not in result.stdout
print('Migration hook failure, success, destination, and missing-version checks passed')
