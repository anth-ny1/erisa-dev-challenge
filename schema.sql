-- ERISA claims CRM schema (SQLite)

PRAGMA foreign_keys = ON;

CREATE TABLE hospitals (
    id INTEGER NOT NULL, 
    code VARCHAR(20) NOT NULL, 
    name VARCHAR(200) NOT NULL, 
    city VARCHAR(100), 
    state VARCHAR(2), 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_hospitals PRIMARY KEY (id), 
    CONSTRAINT uq_hospitals_code UNIQUE (code)
);

CREATE TABLE payers (
    id INTEGER NOT NULL, 
    name VARCHAR(200) NOT NULL, 
    normalized_name VARCHAR(200) NOT NULL, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_payers PRIMARY KEY (id), 
    CONSTRAINT uq_payers_normalized_name UNIQUE (normalized_name)
);

CREATE TABLE users (
    id INTEGER NOT NULL, 
    email VARCHAR(320) NOT NULL, 
    full_name VARCHAR(200) NOT NULL, 
    password_hash VARCHAR(255) NOT NULL, 
    is_active BOOLEAN NOT NULL, 
    is_admin BOOLEAN NOT NULL, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_users PRIMARY KEY (id), 
    CONSTRAINT uq_users_email UNIQUE (email)
);

CREATE TABLE audit_events (
    id INTEGER NOT NULL, 
    user_id INTEGER, 
    action VARCHAR(50) NOT NULL, 
    entity_type VARCHAR(50), 
    entity_id INTEGER, 
    ip_address VARCHAR(45), 
    details JSON, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_audit_events PRIMARY KEY (id), 
    CONSTRAINT fk_audit_events_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
);

CREATE INDEX ix_audit_events_user_id ON audit_events (user_id);

CREATE TABLE claims (
    id INTEGER NOT NULL, 
    hospital_id INTEGER NOT NULL, 
    claim_number VARCHAR(50) NOT NULL, 
    patient_ref VARCHAR(50) NOT NULL, 
    payer_id INTEGER NOT NULL, 
    date_of_service DATE, 
    billed_cents INTEGER NOT NULL, 
    expected_cents INTEGER NOT NULL, 
    denial_date DATE, 
    denial_received_date DATE, 
    denial_reason VARCHAR(200), 
    status VARCHAR(30) NOT NULL, 
    next_follow_up DATE, 
    source_created_at DATETIME, 
    appeal_deadline DATE GENERATED ALWAYS AS (date(denial_received_date, '+180 days')) STORED, 
    updated_at DATETIME, 
    updated_by_id INTEGER, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_claims PRIMARY KEY (id), 
    CONSTRAINT fk_claims_hospital_id_hospitals FOREIGN KEY(hospital_id) REFERENCES hospitals (id), 
    CONSTRAINT fk_claims_payer_id_payers FOREIGN KEY(payer_id) REFERENCES payers (id), 
    CONSTRAINT fk_claims_updated_by_id_users FOREIGN KEY(updated_by_id) REFERENCES users (id), 
    CONSTRAINT uq_claims_hospital_id_claim_number UNIQUE (hospital_id, claim_number), 
    CONSTRAINT ck_claims_claimstatus CHECK (status IN ('New', 'In Review', 'Appealed', 'Paid', 'Denied - Final'))
);

CREATE INDEX ix_claims_payer_id ON claims (payer_id);

CREATE INDEX ix_claims_work_queue ON claims (status, appeal_deadline);

CREATE TABLE import_batches (
    id INTEGER NOT NULL, 
    kind VARCHAR(20) NOT NULL, 
    filename VARCHAR(255) NOT NULL, 
    sha256 VARCHAR(64) NOT NULL, 
    status VARCHAR(20) NOT NULL, 
    rows_total INTEGER NOT NULL, 
    rows_imported INTEGER NOT NULL, 
    rows_skipped INTEGER NOT NULL, 
    uploaded_by_id INTEGER, 
    finished_at DATETIME, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_import_batches PRIMARY KEY (id), 
    CONSTRAINT fk_import_batches_uploaded_by_id_users FOREIGN KEY(uploaded_by_id) REFERENCES users (id)
);

CREATE INDEX ix_import_batches_sha256 ON import_batches (sha256);

CREATE TABLE activities (
    id INTEGER NOT NULL, 
    claim_id INTEGER NOT NULL, 
    type VARCHAR(10) NOT NULL, 
    activity_date DATE NOT NULL, 
    body TEXT NOT NULL, 
    author_name VARCHAR(200), 
    created_by_id INTEGER, 
    import_batch_id INTEGER, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_activities PRIMARY KEY (id), 
    CONSTRAINT fk_activities_claim_id_claims FOREIGN KEY(claim_id) REFERENCES claims (id) ON DELETE CASCADE, 
    CONSTRAINT fk_activities_created_by_id_users FOREIGN KEY(created_by_id) REFERENCES users (id), 
    CONSTRAINT fk_activities_import_batch_id_import_batches FOREIGN KEY(import_batch_id) REFERENCES import_batches (id), 
    CONSTRAINT ck_activities_activitytype CHECK (type IN ('call', 'email', 'chat', 'note'))
);

CREATE INDEX ix_activities_claim_id ON activities (claim_id);

CREATE TABLE ai_summaries (
    id INTEGER NOT NULL, 
    scope VARCHAR(20) NOT NULL, 
    claim_id INTEGER, 
    input_hash VARCHAR(64) NOT NULL, 
    model VARCHAR(100) NOT NULL, 
    content TEXT NOT NULL, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_ai_summaries PRIMARY KEY (id), 
    CONSTRAINT fk_ai_summaries_claim_id_claims FOREIGN KEY(claim_id) REFERENCES claims (id) ON DELETE CASCADE
);

CREATE INDEX ix_ai_summaries_lookup ON ai_summaries (scope, claim_id, input_hash);

CREATE TABLE claim_status_changes (
    id INTEGER NOT NULL, 
    claim_id INTEGER NOT NULL, 
    from_status VARCHAR(30), 
    to_status VARCHAR(30) NOT NULL, 
    reason TEXT, 
    source VARCHAR(10) NOT NULL, 
    changed_by_id INTEGER, 
    import_batch_id INTEGER, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_claim_status_changes PRIMARY KEY (id), 
    CONSTRAINT fk_claim_status_changes_changed_by_id_users FOREIGN KEY(changed_by_id) REFERENCES users (id), 
    CONSTRAINT fk_claim_status_changes_claim_id_claims FOREIGN KEY(claim_id) REFERENCES claims (id) ON DELETE CASCADE, 
    CONSTRAINT fk_claim_status_changes_import_batch_id_import_batches FOREIGN KEY(import_batch_id) REFERENCES import_batches (id)
);

CREATE INDEX ix_claim_status_changes_claim_id ON claim_status_changes (claim_id);

CREATE TABLE claim_versions (
    id INTEGER NOT NULL, 
    claim_id INTEGER NOT NULL, 
    version INTEGER NOT NULL, 
    data JSON NOT NULL, 
    import_batch_id INTEGER, 
    changed_by_id INTEGER, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_claim_versions PRIMARY KEY (id), 
    CONSTRAINT fk_claim_versions_changed_by_id_users FOREIGN KEY(changed_by_id) REFERENCES users (id), 
    CONSTRAINT fk_claim_versions_claim_id_claims FOREIGN KEY(claim_id) REFERENCES claims (id) ON DELETE CASCADE, 
    CONSTRAINT fk_claim_versions_import_batch_id_import_batches FOREIGN KEY(import_batch_id) REFERENCES import_batches (id), 
    CONSTRAINT uq_claim_versions_claim_id_version UNIQUE (claim_id, version)
);

CREATE INDEX ix_claim_versions_claim_id ON claim_versions (claim_id);

CREATE TABLE import_issues (
    id INTEGER NOT NULL, 
    batch_id INTEGER NOT NULL, 
    row_number INTEGER NOT NULL, 
    severity VARCHAR(10) NOT NULL, 
    message TEXT NOT NULL, 
    raw_row JSON, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_import_issues PRIMARY KEY (id), 
    CONSTRAINT fk_import_issues_batch_id_import_batches FOREIGN KEY(batch_id) REFERENCES import_batches (id) ON DELETE CASCADE
);

CREATE INDEX ix_import_issues_batch_id ON import_issues (batch_id);

CREATE TABLE payments (
    id INTEGER NOT NULL, 
    claim_id INTEGER NOT NULL, 
    payment_date DATE NOT NULL, 
    amount_cents INTEGER NOT NULL, 
    reference VARCHAR(50) NOT NULL, 
    created_by_id INTEGER, 
    import_batch_id INTEGER, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_payments PRIMARY KEY (id), 
    CONSTRAINT fk_payments_claim_id_claims FOREIGN KEY(claim_id) REFERENCES claims (id) ON DELETE CASCADE, 
    CONSTRAINT fk_payments_created_by_id_users FOREIGN KEY(created_by_id) REFERENCES users (id), 
    CONSTRAINT fk_payments_import_batch_id_import_batches FOREIGN KEY(import_batch_id) REFERENCES import_batches (id), 
    CONSTRAINT uq_payments_claim_id_reference UNIQUE (claim_id, reference)
);

CREATE INDEX ix_payments_claim_id ON payments (claim_id);

CREATE INDEX ix_payments_payment_date ON payments (payment_date);

CREATE TABLE activity_versions (
    id INTEGER NOT NULL, 
    activity_id INTEGER NOT NULL, 
    version INTEGER NOT NULL, 
    type VARCHAR(10) NOT NULL, 
    activity_date DATE NOT NULL, 
    body TEXT NOT NULL, 
    edit_reason TEXT, 
    changed_by_id INTEGER, 
    created_at DATETIME DEFAULT (CURRENT_TIMESTAMP) NOT NULL, 
    CONSTRAINT pk_activity_versions PRIMARY KEY (id), 
    CONSTRAINT fk_activity_versions_activity_id_activities FOREIGN KEY(activity_id) REFERENCES activities (id) ON DELETE CASCADE, 
    CONSTRAINT fk_activity_versions_changed_by_id_users FOREIGN KEY(changed_by_id) REFERENCES users (id), 
    CONSTRAINT uq_activity_versions_activity_id_version UNIQUE (activity_id, version), 
    CONSTRAINT ck_activity_versions_activitytype CHECK (type IN ('call', 'email', 'chat', 'note'))
);

CREATE INDEX ix_activity_versions_activity_id ON activity_versions (activity_id);
