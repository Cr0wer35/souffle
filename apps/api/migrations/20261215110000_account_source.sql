-- « Comment avez-vous connu Souffle ? »: optional, asked once at the end of the app's setup, kept with the account and
-- deleted with it. The code is checked by the API (`auth::source`), not here: a new answer needs no migration.
-- The words are those of « Autre » only, 80 characters at most, never in a log.

ALTER TABLE accounts
    ADD COLUMN source text,
    ADD COLUMN source_detail text CHECK (char_length(source_detail) <= 80);
