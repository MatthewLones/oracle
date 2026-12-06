"""Prepare the Mac relay and app configuration without putting an API key in the app."""
import os
import secrets
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent
path = root / '.env.local'
lines = path.read_text().splitlines() if path.exists() else []
values = dict(line.split('=', 1) for line in lines if '=' in line and not line.startswith('#'))
token = values.get('ORACLE_DEVICE_TOKEN') or secrets.token_hex(32)
if not values.get('ORACLE_DEVICE_TOKEN'):
    lines.append('ORACLE_DEVICE_TOKEN=' + token)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, 'w') as output: output.write('\n'.join(lines) + '\n')
os.chmod(path, 0o600)
host = subprocess.check_output(['scutil', '--get', 'LocalHostName'], text=True).strip() + '.local'
config = root.parent / 'Config/Oracle.local.xcconfig'
config.write_text('ORACLE_BACKEND_HOST = ' + host + '\nORACLE_BACKEND_PORT = 8787\nORACLE_DEVICE_TOKEN = ' + token + '\n')
os.chmod(config, 0o600)
print('Prepared the Mac service and private iPhone connection configuration.')
