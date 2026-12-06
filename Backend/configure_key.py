"""Enter an API key locally; never echo it or place it in shell history."""
import getpass
import os
import argparse
from pathlib import Path

root = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument('--provider', choices=['openai', 'openrouter'], default='openai')
provider = parser.parse_args().provider
name = 'OPENROUTER_API_KEY' if provider == 'openrouter' else 'OPENAI_API_KEY'
secret = getpass.getpass(('OpenRouter' if provider == 'openrouter' else 'OpenAI') + ' API key (hidden): ').strip()
if not secret.startswith('sk-') or any(c.isspace() for c in secret):
    raise SystemExit('That does not look like a secret API key. Nothing was changed.')
path = root / '.env.local'
lines = path.read_text().splitlines() if path.exists() else []
lines = [line for line in lines if not line.startswith(name + '=')]
lines.append(name + '=' + secret)
if provider == 'openrouter':
    lines = [line for line in lines if not line.startswith('ORACLE_TRANSCRIPTION_PROVIDER=')]
    lines.append('ORACLE_TRANSCRIPTION_PROVIDER=openrouter')
temporary = path.with_suffix('.pending')
fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, 'w') as output:
    output.write('\n'.join(lines) + '\n')
os.replace(temporary, path)
os.chmod(path, 0o600)
print('API key saved locally. Oracle will use it on the next call.')
