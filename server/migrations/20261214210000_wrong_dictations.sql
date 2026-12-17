-- « Cette dictée est fausse » (kind 'dictation'): what was heard and what was written; `message` says what should have
-- been. The three are erased once settled, after 30 days at most (`feedback::record`).
ALTER TABLE feedback ADD COLUMN heard text;
ALTER TABLE feedback ADD COLUMN written text;
