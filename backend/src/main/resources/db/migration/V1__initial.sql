CREATE TABLE players (
 id UUID PRIMARY KEY,
 email VARCHAR(254) UNIQUE NOT NULL,
 nickname VARCHAR(24) NOT NULL,
 password_hash VARCHAR(100) NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE game_results (
 id UUID PRIMARY KEY,
 player_id UUID NOT NULL REFERENCES players(id),
 mode VARCHAR(16) NOT NULL,
 outcome VARCHAR(16) NOT NULL,
 wins INT NOT NULL,
 draws INT NOT NULL,
 rounds INT NOT NULL,
 moves TEXT NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX results_player ON game_results(player_id, mode);
