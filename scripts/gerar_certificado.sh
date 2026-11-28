#!/usr/bin/env bash
# Cria um certificado TLS "autoassinado" para testes no seu PC.
# (Na VPS, mais para a frente, trocaremos por um certificado de verdade.)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p certs
if [ -f certs/servidor.crt ]; then
  echo "Certificado já existe em certs/. Nada a fazer."
  exit 0
fi
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
  -keyout certs/servidor.key -out certs/servidor.crt -days 365 \
  -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" 2>/dev/null
chmod 600 certs/servidor.key
echo "Certificado criado: certs/servidor.crt (válido por 1 ano)"
