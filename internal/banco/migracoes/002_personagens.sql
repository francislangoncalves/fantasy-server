-- Personagens. Cada conta pode ter até 3 (regra conferida no servidor).
CREATE TABLE personagens (
    id         BIGSERIAL   PRIMARY KEY,
    conta_id   BIGINT      NOT NULL REFERENCES contas(id) ON DELETE CASCADE,
    nome       TEXT        NOT NULL,
    classe     TEXT        NOT NULL,
    nivel      INT         NOT NULL DEFAULT 1 CHECK (nivel BETWEEN 1 AND 200),
    xp         BIGINT      NOT NULL DEFAULT 0 CHECK (xp >= 0),
    hp         INT         NOT NULL CHECK (hp >= 0),
    hp_max     INT         NOT NULL CHECK (hp_max > 0),
    mp         INT         NOT NULL CHECK (mp >= 0),
    mp_max     INT         NOT NULL CHECK (mp_max >= 0),
    ouro       BIGINT      NOT NULL DEFAULT 0 CHECK (ouro >= 0),
    mapa       TEXT        NOT NULL,
    pos_x      DOUBLE PRECISION NOT NULL,
    pos_y      DOUBLE PRECISION NOT NULL,
    pos_z      DOUBLE PRECISION NOT NULL,
    criado_em  TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_uso TIMESTAMPTZ
);
-- Nome único no servidor inteiro, sem diferenciar maiúsculas.
CREATE UNIQUE INDEX personagens_nome_unico ON personagens (lower(nome));
CREATE INDEX personagens_conta ON personagens (conta_id);
