#!/bin/zsh
cd "${0:A:h}"
exec /usr/bin/python3 configure_key.py --provider openrouter
