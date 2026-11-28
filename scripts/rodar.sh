#!/usr/bin/env bash
# Liga o servidor usando as configurações do .env. Para desligar: Ctrl+C.
set -euo pipefail
cd "$(dirname "$0")/.."
sudo service postgresql start >/dev/null 2>&1 || true
set -a; source .env; set +a
exec go run ./cmd/servidor
