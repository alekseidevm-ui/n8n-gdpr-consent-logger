# n8n GDPR Consent Logger

> Minimal, production-shaped n8n workflow that captures, stores, and exposes user consent events for GDPR Article 7 ("Conditions for consent") compliance.

**Status:** demo / reference implementation
**Stack:** n8n self-hosted, PostgreSQL (or SQLite for demo), HTML/JS widget
**Author:** [Aleksei](https://github.com/alekseidevm-ui) — `aleksei.dev.m@gmail.com`
**License:** MIT

---

## What this solves

Under GDPR Article 7, controllers must be able to **demonstrate** that the data subject has consented to processing of their personal data. In practice this means:

- A consent event must be **logged with a verifiable timestamp**
- The **lawful basis** (purpose, scope) must be recorded at the moment of consent
- The user must be able to **withdraw** as easily as they consented (Art. 7(3))
- The controller must be able to **produce the record** on request from a supervisory authority

Most cookie banners log nothing useful, store an opaque cookie value, and cannot answer "what exactly did this user consent to and when?". This workflow fixes that.

## Architecture

```
┌───────────────┐         ┌────────────────────┐         ┌──────────────────┐
│  Website page │ ──────► │  n8n Webhook       │ ──────► │  Postgres /      │
│  consent UI   │  POST   │  /consent/log      │  INSERT │  consent_events  │
└───────────────┘         └────────────────────┘         └──────────────────┘
                                  │                              │
                                  │                              │ GET
                                  ▼                              ▼
                          ┌────────────────┐           ┌──────────────────┐
                          │  /consent/     │ ◄──────── │  Subject access  │
                          │  export (GET)  │           │  request handler │
                          └────────────────┘           └──────────────────┘
```

### Data captured per event

| Field | Why it matters under GDPR |
|---|---|
| `subject_id` (hashed) | Subject access requests need identity link, but raw email = unnecessary PII |
| `timestamp` (UTC, ISO 8601) | Art. 7(1) — proof of when consent was given |
| `lawful_basis` (enum) | One of: `consent`, `legitimate_interest`, `contract`, `legal_obligation`, `vital_interest`, `public_task` |
| `purposes` (array) | Specific purposes — Art. 5(1)(b) "specified, explicit and legitimate" |
| `scopes` (array) | E.g. `["analytics_cookies", "marketing_emails", "third_party_sharing"]` |
| `policy_version` | Which privacy policy version the user agreed to |
| `ui_locale` | Which language the consent screen was shown in (proof of informed consent) |
| `ip_hash` | SHA-256 of IP+daily salt — fraud/replay check without storing raw IP |
| `user_agent_family` | Browser family, not full UA string (minimization) |
| `withdrawal_of` | If this event withdraws a prior consent, references that event's id |

### What is NOT stored

- Raw IP address (only daily-salted hash)
- Full user-agent string (browser family only)
- Email or full name (only hashed `subject_id`)
- Anything not strictly required to prove consent

This is Art. 5(1)(c) — **data minimization** — applied to the consent record itself.

## Quick start

### 1. Import the workflow

```bash
# In your n8n instance:
# Settings → Workflows → Import from File
# Pick: workflows/gdpr-consent-logger.json
```

### 2. Set credentials

The workflow uses two n8n credentials:

- `Postgres GDPR Consent DB` — connection to your Postgres
- `GDPR Salt` (HTTP Header Auth) — daily rotation salt for IP hashing (use a random 32-byte hex string, rotate daily via cron)

### 3. Create the schema

```bash
psql -d your_db -f schema/001_create_consent_events.sql
```

### 4. Wire up the widget

Drop `demo-widget/consent.html` next to your page. It POSTs to your n8n webhook on consent / withdrawal.

For production: replace the inline `fetch()` with your own consent banner of choice (Cookiebot, OneTrust, custom). The contract is just an HTTP POST with the documented JSON body.

### 5. Verify the flow

```bash
# Submit a synthetic consent event
curl -X POST https://your-n8n.example.com/webhook/consent/log \
  -H "Content-Type: application/json" \
  -d @docs/sample-consent-event.json

# Query back
curl https://your-n8n.example.com/webhook/consent/export?subject_id=abc123
```

Expected: 1 row inserted, then returned in the export.

## Subject access requests (Art. 15)

The `/consent/export` endpoint accepts `?subject_id=<hashed>` and returns all events for that subject in chronological order. Use this to answer Data Subject Access Requests in seconds, not weeks.

To map a real email to its `subject_id` hash, your application layer computes:

```
subject_id = sha256(lowercased_email + monthly_subject_salt)
```

Keep the `monthly_subject_salt` in your application's secret store, **not** in this database. That gives you:
- Lookup possible when the user identifies themselves (you can re-compute the hash)
- Database leak does not expose the email list

## Withdrawal (Art. 7(3))

Withdrawal of consent must be as easy as giving it. The widget exposes a "Withdraw consent" button that POSTs the same endpoint with `lawful_basis: "withdrawal"` and `withdrawal_of: "<original event id>"`.

The export endpoint returns the **effective** consent state at any point in time by replaying events chronologically.

## What this demo does NOT do

To be honest about scope:

- **Not a cookie banner.** It's the audit-trail layer behind one. Use any banner UI you like.
- **Not a DPIA tool.** A Data Protection Impact Assessment is a separate compliance exercise.
- **Not legal advice.** Talk to a DPO or qualified lawyer before relying on this in production.

## Why n8n instead of a custom service

- **Auditability:** Every node in the workflow is visible; logic is not buried in code
- **Self-hosted:** Data never leaves your infrastructure (relevant for EU controllers)
- **Replaceable parts:** Swap Postgres for ClickHouse, add Sentry/OpenTelemetry, route notifications — all without rewriting business logic
- **n8n on a single Hetzner CX22 (€4/month)** handles thousands of consent events per minute

## Related artefacts

- [claude-data-anonymizer](https://github.com/alekseidevm-ui/claude-data-anonymizer) — companion repo, anonymizes free-text before storage (Art. 25)

## Contact

For questions or paid implementation help: open an issue on this repo.
