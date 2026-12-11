#!/bin/bash -l
# Launched by systemd as a login shell, so Claude sessions get the same PATH and
# environment as an SSH session. Never set VITE_IS_PLATFORM: it disables login.
export PATH="$HOME/.local/opt/node/bin:$HOME/.local/bin:$PATH"
unset VITE_IS_PLATFORM
cd "$(dirname "$0")/.." || exit 1
exec node dist-server/server/index.js
