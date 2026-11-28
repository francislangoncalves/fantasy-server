#!/usr/bin/env bash
# Cria o usuário e o banco "fantasy" no PostgreSQL com uma senha aleatória
# forte, e grava a configuração no arquivo .env (só você pode ler).
set -euo pipefail
cd "$(dirname "$0")/.."

sudo service postgresql start >/dev/null 2>&1 || true

SENHA=$(openssl rand -hex 24)
if sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='fantasy'" | grep -q 1; then
  sudo -u postgres psql -qc "ALTER ROLE fantasy WITH LOGIN PASSWORD '$SENHA'"
  echo "Usuário 'fantasy' já existia: senha renovada."
else
  sudo -u postgres psql -qc "CREATE ROLE fantasy WITH LOGIN PASSWORD '$SENHA'"
  echo "Usuário 'fantasy' criado."
fi
if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname='fantasy'" | grep -q 1; then
  sudo -u postgres createdb -O fantasy fantasy
  echo "Banco 'fantasy' criado."
fi

cat > .env <<ENV
FANTASY_ENDERECO=0.0.0.0:7443
FANTASY_BANCO_URL=postgres://fantasy:${SENHA}@localhost:5432/fantasy?sslmode=disable
FANTASY_CERT=certs/servidor.crt
FANTASY_CHAVE=certs/servidor.key
FANTASY_MAX_CONEXOES_POR_IP=5
ENV
chmod 600 .env
echo "Configuração salva em .env (não compartilhe este arquivo)."
