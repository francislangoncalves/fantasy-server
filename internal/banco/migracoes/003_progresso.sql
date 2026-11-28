-- Progresso do personagem (skills, inventário, equipamento, missões, título),
-- guardado como JSON. Conferido e alterado só pelo servidor.
ALTER TABLE personagens ADD COLUMN progresso JSONB NOT NULL DEFAULT '{}';
ALTER TABLE personagens ADD CONSTRAINT personagens_nivel_max CHECK (nivel BETWEEN 1 AND 20) NOT VALID;
