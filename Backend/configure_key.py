"""Enter an API key locally; never echo it or place it in shell history."""
import getpass
import os
from pathlib import Path

root = Path(__file__).resolve().parent
secret = getpass.getpass('OpenAI API key (hidden): ').strip()
if not secret.startswith('sk-') or any(c.isspace() for c in secret):
    raise SystemExit('That does not look like an OpenAI secret API key. Nothing was changed.')
path = root / '.env.local'
lines = path.read_text().splitlines() if path.exists() else []
lines = [line for line in lines if not line.startswith('OPENAI_API_KEY=')]
lines.append('OPENAI_API_KEY=' + secret)
temporary = path.with_suffix('.pending')
fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, 'w') as output:
    output.write('\n'.join(lines) + '\n')
os.replace(temporary, path)
os.chmod(path, 0o600)
print('API key saved locally. Oracle will use it on the next call.')
