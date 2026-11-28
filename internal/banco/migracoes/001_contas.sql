-- Contas dos jogadores. A senha NUNCA é guardada, só o hash Argon2id.
CREATE TABLE contas (
    id             BIGSERIAL PRIMARY KEY,
    usuario        TEXT        NOT NULL,
    hash_senha     TEXT        NOT NULL,
    criada_em      TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_login   TIMESTAMPTZ,
    falhas_login   INT         NOT NULL DEFAULT 0,
    bloqueada_ate  TIMESTAMPTZ,
    banida         BOOLEAN     NOT NULL DEFAULT false
);
-- "Fom" e "fom" contam como o mesmo nome.
CREATE UNIQUE INDEX contas_usuario_unico ON contas (lower(usuario));

-- Sessões abertas após o login (guardamos só o hash do token).
CREATE TABLE sessoes (
    hash_token  BYTEA       PRIMARY KEY,
    conta_id    BIGINT      NOT NULL REFERENCES contas(id) ON DELETE CASCADE,
    criada_em   TIMESTAMPTZ NOT NULL DEFAULT now(),
    expira_em   TIMESTAMPTZ NOT NULL
);
CREATE INDEX sessoes_conta ON sessoes (conta_id);

-- Registro de auditoria: tudo o que importa fica anotado aqui.
CREATE TABLE auditoria (
    id        BIGSERIAL   PRIMARY KEY,
    momento   TIMESTAMPTZ NOT NULL DEFAULT now(),
    evento    TEXT        NOT NULL,
    conta_id  BIGINT      REFERENCES contas(id) ON DELETE SET NULL,
    ip        TEXT        NOT NULL,
    detalhes  JSONB       NOT NULL DEFAULT '{}'
);
CREATE INDEX auditoria_momento ON auditoria (momento);
CREATE INDEX auditoria_ip ON auditoria (ip, momento);
