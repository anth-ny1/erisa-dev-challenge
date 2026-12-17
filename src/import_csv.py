"""Import hospital CSV files into the SQLite database.

The file type (accounts, claims, payments, activities) is detected from its header.
Re-importing a file is safe: existing rows are matched and never duplicated.
"""
import argparse
import csv
import sqlite3
import sys
from datetime import datetime
from decimal import Decimal
from pathlib import Path

DEFAULT_DB = Path(__file__).resolve().parent.parent / "var" / "erisa.db"
STATUSES = {"New", "In Review", "Appealed", "Paid", "Denied - Final"}
ACTIVITY_TYPES = {"call", "email", "chat", "note"}

# Header columns that identify each kind of file. Hospitals must load before claims,
# and claims before payments and activities, so files are imported in this order.
KINDS = {
    "accounts": {"account_id", "hospital_name"},
    "claims": {"account_id", "claim_number", "payer_name", "status"},
    "payments": {"account_id", "claim_number", "amount", "reference"},
    "activities": {"account_id", "claim_number", "type", "note"},
}


# --- Cleaning helpers: the files come from different systems and formats vary. ---

def clean(value):
    return " ".join((value or "").split())


def claim_number(value):
    # "  001895285" and "1895285" are the same claim; so are "437517a" and "437517A".
    return clean(value).upper().lstrip("0")


def cents(value):
    value = clean(value).replace("$", "").replace(",", "")
    return int(Decimal(value) * 100) if value else None


def iso_date(value):
    value = clean(value)
    if not value:
        return None
    for fmt in ("%Y-%m-%d", "%m/%d/%Y"):
        try:
            return datetime.strptime(value, fmt).date().isoformat()
        except ValueError:
            pass
    raise ValueError(f"unrecognized date {value!r}")


def detect_kind(header):
    for kind, columns in KINDS.items():
        if columns <= set(header):
            return kind
    return None


# --- Lookups: one query each, loaded into memory instead of querying per row. ---

def hospital_ids(db):
    return dict(db.execute("SELECT code, id FROM hospitals"))


def claim_ids(db):
    rows = db.execute("SELECT h.code, c.claim_number, c.id FROM claims c JOIN hospitals h ON h.id = c.hospital_id")
    return {(code, number): id_ for code, number, id_ in rows}


# --- Importers: each returns (rows written, list of skipped-row messages). ---

def import_accounts(db, rows):
    data = [(clean(r["account_id"]).upper(), clean(r["hospital_name"]), clean(r.get("city")) or None,
             clean(r.get("state")).upper() or None) for r in rows]
    # Insert new hospitals; update existing ones only if something changed.
    cur = db.executemany(
        """INSERT INTO hospitals (code, name, city, state) VALUES (?, ?, ?, ?)
           ON CONFLICT (code) DO UPDATE SET name = excluded.name, city = excluded.city, state = excluded.state
           WHERE (name, city, state) IS NOT (excluded.name, excluded.city, excluded.state)""",
        data,
    )
    return cur.rowcount, []


def import_claims(db, rows):
    hospitals, skipped, latest = hospital_ids(db), [], {}
    for line, r in rows:
        try:
            code = clean(r["account_id"]).upper()
            if code not in hospitals:
                raise ValueError(f"unknown hospital {code!r}")
            status = clean(r["status"])
            if status not in STATUSES:
                raise ValueError(f"unknown status {status!r}")
            claim = {
                "hospital_id": hospitals[code],
                "claim_number": claim_number(r["claim_number"]),
                "patient_ref": clean(r["patient_ref"]),
                "payer": clean(r["payer_name"]) or "Unknown",
                "date_of_service": iso_date(r["date_of_service"]),
                "billed_cents": cents(r["billed_amount"]),
                "expected_cents": cents(r["expected_amount"]),
                "denial_date": iso_date(r["denial_date"]),
                "denial_received_date": iso_date(r["denial_received_date"]),
                "denial_reason": clean(r["denial_reason"]) or None,
                "status": status,
                "next_follow_up": iso_date(r["next_follow_up"]),
                "source_created_at": clean(r["created_at"]) or None,
            }
        except (ValueError, ArithmeticError) as e:
            skipped.append(f"line {line}: {e}")
            continue
        # Hospitals resend claims: within one file keep only the newest version of each.
        key = (claim["hospital_id"], claim["claim_number"])
        if key not in latest or (claim["source_created_at"] or "") >= (latest[key]["source_created_at"] or ""):
            latest[key] = claim

    # Payers are matched case-insensitively, so "SUMMIT BENEFITS GROUP" and "Summit Benefits Group" are one payer.
    names = {}
    for c in latest.values():
        # Prefer the mixed-case spelling as the display name.
        if c["payer"].upper() not in names or names[c["payer"].upper()].isupper():
            names[c["payer"].upper()] = c["payer"]
    db.executemany("INSERT OR IGNORE INTO payers (name, normalized_name) VALUES (?, ?)",
                   [(name, key) for key, name in names.items()])
    payers = dict(db.execute("SELECT normalized_name, id FROM payers"))
    for c in latest.values():
        c["payer_id"] = payers[c.pop("payer").upper()]

    # Insert new claims; replace an existing claim only if this version is newer than the stored one.
    cur = db.executemany(
        """INSERT INTO claims (hospital_id, claim_number, patient_ref, payer_id, date_of_service, billed_cents,
               expected_cents, denial_date, denial_received_date, denial_reason, status, next_follow_up, source_created_at)
           VALUES (:hospital_id, :claim_number, :patient_ref, :payer_id, :date_of_service, :billed_cents,
               :expected_cents, :denial_date, :denial_received_date, :denial_reason, :status, :next_follow_up, :source_created_at)
           ON CONFLICT (hospital_id, claim_number) DO UPDATE SET
               patient_ref = excluded.patient_ref, payer_id = excluded.payer_id, date_of_service = excluded.date_of_service,
               billed_cents = excluded.billed_cents, expected_cents = excluded.expected_cents,
               denial_date = excluded.denial_date, denial_received_date = excluded.denial_received_date,
               denial_reason = excluded.denial_reason, status = excluded.status,
               next_follow_up = excluded.next_follow_up, source_created_at = excluded.source_created_at,
               updated_at = CURRENT_TIMESTAMP
           WHERE claims.source_created_at IS NULL OR excluded.source_created_at > claims.source_created_at""",
        list(latest.values()),
    )
    return cur.rowcount, skipped


def import_payments(db, rows):
    claims, skipped, data = claim_ids(db), [], set()
    for line, r in rows:
        try:
            key = (clean(r["account_id"]).upper(), claim_number(r["claim_number"]))
            if key not in claims:
                raise ValueError(f"no claim {key[1]} for hospital {key[0]}")
            # The reference number identifies a payment; the same one often arrives twice.
            data.add((claims[key], iso_date(r["payment_date"]), cents(r["amount"]), clean(r["reference"]).upper()))
        except (ValueError, ArithmeticError) as e:
            skipped.append(f"line {line}: {e}")
    cur = db.executemany(
        "INSERT OR IGNORE INTO payments (claim_id, payment_date, amount_cents, reference) VALUES (?, ?, ?, ?)", data
    )
    return cur.rowcount, skipped


def import_activities(db, rows):
    claims, skipped, data = claim_ids(db), [], set()
    for line, r in rows:
        try:
            key = (clean(r["account_id"]).upper(), claim_number(r["claim_number"]))
            if key not in claims:
                raise ValueError(f"no claim {key[1]} for hospital {key[0]}")
            kind = clean(r["type"]).lower()
            if kind not in ACTIVITY_TYPES:
                raise ValueError(f"unknown activity type {kind!r}")
            data.add((claims[key], kind, iso_date(r["activity_date"]), r["note"].strip(), clean(r["author"]) or None))
        except ValueError as e:
            skipped.append(f"line {line}: {e}")
    # Activities have no ID in the file, so an identical claim/type/date/note/author counts as a duplicate.
    existing = set(db.execute("SELECT claim_id, type, activity_date, body, author_name FROM activities"))
    cur = db.executemany(
        "INSERT INTO activities (claim_id, type, activity_date, body, author_name) VALUES (?, ?, ?, ?, ?)",
        data - existing,
    )
    return cur.rowcount, skipped


IMPORTERS = {"accounts": import_accounts, "claims": import_claims,
             "payments": import_payments, "activities": import_activities}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("files", nargs="+", type=Path)
    parser.add_argument("--db", type=Path, default=DEFAULT_DB)
    args = parser.parse_args()

    files = []
    for path in args.files:
        with path.open(newline="", encoding="utf-8-sig") as f:
            reader = csv.DictReader(f)
            kind = detect_kind(reader.fieldnames or [])
            if not kind:
                sys.exit(f"{path}: unrecognized columns {reader.fieldnames}")
            # Line numbers start at 2 because line 1 is the header.
            rows = [r for r in reader] if kind == "accounts" else list(enumerate(reader, start=2))
        files.append((list(KINDS).index(kind), path, kind, rows))

    db = sqlite3.connect(args.db)
    db.execute("PRAGMA foreign_keys = ON")
    # One transaction for everything: either every file imports or nothing changes.
    with db:
        for _, path, kind, rows in sorted(files, key=lambda f: f[0]):
            written, skipped = IMPORTERS[kind](db, rows)
            print(f"{path.name}: {kind}, {written} rows added or updated, {len(skipped)} skipped")
            for message in skipped:
                print(f"  skipped {message}")
    db.close()


if __name__ == "__main__":
    main()
