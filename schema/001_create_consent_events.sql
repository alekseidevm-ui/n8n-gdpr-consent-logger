-- GDPR Consent Events — Article 7 audit trail
--
-- Append-only log of consent grants and withdrawals.
-- Never UPDATE or DELETE rows from this table — a withdrawal is a new row
-- that references the prior grant via withdrawal_of.
--
-- Retention: subject to your own retention policy. Recommended: keep at
-- least 3 years past last user activity (statute of limitations for most
-- supervisory authority complaints in EU).

CREATE TYPE lawful_basis_enum AS ENUM (
    'consent',
    'legitimate_interest',
    'contract',
    'legal_obligation',
    'vital_interest',
    'public_task',
    'withdrawal'
);

CREATE TABLE consent_events (
    id              BIGSERIAL PRIMARY KEY,
    event_uuid      UUID NOT NULL DEFAULT gen_random_uuid() UNIQUE,
    subject_id      TEXT NOT NULL,                 -- hashed; never raw email
    occurred_at     TIMESTAMPTZ NOT NULL,          -- when the user clicked
    received_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),  -- when we logged

    lawful_basis    lawful_basis_enum NOT NULL,
    purposes        TEXT[] NOT NULL,               -- e.g. {'analytics','marketing'}
    scopes          TEXT[] NOT NULL,               -- e.g. {'cookies','email_list'}

    policy_version  TEXT NOT NULL,                 -- e.g. 'privacy-v3.2-2026-04'
    ui_locale       TEXT NOT NULL,                 -- e.g. 'lv-LV', 'en-GB'

    ip_hash         TEXT NOT NULL,                 -- sha256(ip + daily_salt)
    user_agent_family TEXT NOT NULL,               -- e.g. 'Firefox/desktop'

    withdrawal_of   UUID REFERENCES consent_events(event_uuid),

    CHECK (
        (lawful_basis = 'withdrawal' AND withdrawal_of IS NOT NULL)
        OR
        (lawful_basis <> 'withdrawal' AND withdrawal_of IS NULL)
    )
);

CREATE INDEX idx_consent_events_subject ON consent_events(subject_id, occurred_at DESC);
CREATE INDEX idx_consent_events_received ON consent_events(received_at);
CREATE INDEX idx_consent_events_basis ON consent_events(lawful_basis);

COMMENT ON TABLE consent_events IS
    'Append-only GDPR Art. 7 consent audit trail. Never UPDATE or DELETE.';
COMMENT ON COLUMN consent_events.subject_id IS
    'sha256(lowercase_email + monthly_subject_salt). Salt lives in app layer.';
COMMENT ON COLUMN consent_events.ip_hash IS
    'sha256(client_ip + daily_salt). Daily salt rotated to limit linkability.';
