#!/bin/bash
# Lets CloudCLI chat with the local models on the TaskGen satellite (GarageTop: Ollama + ComfyUI).
#
# CloudCLI has no satellite code of its own: its OpenCode provider runs `opencode`, and OpenCode
# talks to TaskGen's scoped Chat Completions gateway (/local/v1), which forwards to the approved
# satellite. TaskGen holds the satellite secret; OpenCode only gets the gateway credential, read
# from TaskGen's data/local-gateway-token at request time (never copied into the config).
#
#   deploy/setup-taskgen-local.sh            install/upgrade OpenCode, add the provider, restart CloudCLI
#   deploy/setup-taskgen-local.sh --check    only show what the gateway currently offers
#
# Env overrides: TASKGEN_URL (http://192.168.1.86:8097), TASKGEN_GATEWAY_TOKEN_FILE
# (~/dev/TaskGen/data/local-gateway-token), OPENCODE_VERSION (pinned below), CONTEXT (32768),
# OUTPUT (4096). CONTEXT must not exceed the Ollama context length on the satellite
# (OLLAMA_CONTEXT_LENGTH there); OpenCode's own prompt plus tools is roughly 10k tokens.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/opt/node/bin:$HOME/.local/bin:$PATH"
TASKGEN_URL=${TASKGEN_URL:-http://192.168.1.86:8097}
TOKEN_FILE=${TASKGEN_GATEWAY_TOKEN_FILE:-$HOME/dev/TaskGen/data/local-gateway-token}
OPENCODE_VERSION=${OPENCODE_VERSION:-1.19.6}   # CloudCLI needs >= 1.1.8
CONFIG=${OPENCODE_CONFIG_FILE:-$HOME/.config/opencode/opencode.json}

[ -r "$TOKEN_FILE" ] || { echo "No gateway credential at $TOKEN_FILE (TaskGen creates it on startup)."; exit 1; }
MODELS_JSON=$(curl -sS -m 15 -H "Authorization: Bearer $(cat "$TOKEN_FILE")" -w '\n%{http_code}' "$TASKGEN_URL/local/v1/models")
CODE=${MODELS_JSON##*$'\n'}; MODELS_JSON=${MODELS_JSON%$'\n'*}
if [ "$CODE" != 200 ]; then
  echo "Gateway answered HTTP $CODE: $MODELS_JSON"
  echo "Check TaskGen Settings: local harness enabled, not paused, an approved satellite selected and online."
  exit 1
fi
MODELS=$(python3 -c 'import json,sys; print("\n".join(m["id"] for m in json.load(sys.stdin)["data"]))' <<<"$MODELS_JSON")
[ -n "$MODELS" ] || { echo "The satellite has no models installed; download one in TaskGen → Models & profiles."; exit 1; }
echo "Satellite models:"; echo "$MODELS" | sed 's/^/  /'
[ "${1:-}" = --check ] && exit 0

have=$(opencode --version 2>/dev/null || true)
if [ "$have" != "$OPENCODE_VERSION" ]; then
  echo "Installing opencode-ai@$OPENCODE_VERSION (had: ${have:-none})"
  npm install -g --no-audit --no-fund "opencode-ai@$OPENCODE_VERSION"
fi
opencode --version

mkdir -p "$(dirname "$CONFIG")"
[ -f "$CONFIG" ] && cp -p "$CONFIG" "$CONFIG.bak.$(date +%Y%m%d%H%M%S)"
MODELS="$MODELS" python3 - "$CONFIG" "$TOKEN_FILE" "$TASKGEN_URL" "${CONTEXT:-32768}" "${OUTPUT:-4096}" <<'PY'
import json, os, sys
path, token_file, url, context, output = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
models = [m for m in os.environ['MODELS'].split() if m]
cfg = json.load(open(path)) if os.path.exists(path) and os.path.getsize(path) else {}
cfg.setdefault('$schema', 'https://opencode.ai/config.json')
# Only the taskgen-local provider is replaced; everything else the user set is kept.
cfg.setdefault('provider', {})['taskgen-local'] = {
    'npm': '@ai-sdk/openai-compatible',
    'name': 'GarageTop via TaskGen',
    'options': {'baseURL': url.rstrip('/') + '/local/v1', 'apiKey': '{file:' + token_file + '}'},
    'models': {m: {'name': m + ' (GarageTop)', 'tool_call': True,
                   'limit': {'context': context, 'output': output}} for m in models},
}
# Point chats and the small helper (titles, summaries) at the satellite, keeping a satellite model
# already chosen, so nothing silently falls back to a hosted model.
for key in ('model', 'small_model'):
    if not str(cfg.get(key, '')).startswith('taskgen-local/') or cfg[key].split('/', 1)[1] not in models:
        cfg[key] = 'taskgen-local/' + models[0]
tmp = path + '.tmp'
with open(tmp, 'w') as f:
    json.dump(cfg, f, indent=2)
    f.write('\n')
os.replace(tmp, path)
print('Wrote', path, '-> default', cfg['model'])
PY

echo "OpenCode sees:"; opencode models taskgen-local || opencode models | grep taskgen-local || true
systemctl --user restart cloudcli
echo "CloudCLI restarted. In CloudCLI pick OpenCode and a taskgen-local/<model> entry."
