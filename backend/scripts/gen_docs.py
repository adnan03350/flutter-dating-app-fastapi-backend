"""Regenerates API_DOCUMENTATION.md and DATABASE_SCHEMA.md from the code, so they cannot drift.

    python -m scripts.gen_docs
"""
from pathlib import Path

from app import models  # noqa: F401
from app.db import Base
from app.main import app

ROOT = Path(__file__).resolve().parents[2]


def api_docs() -> str:
    spec = app.openapi()
    by_tag: dict[str, list[str]] = {}
    for path, ops in sorted(spec["paths"].items()):
        for method, op in ops.items():
            tag = (op.get("tags") or ["other"])[0]
            summary = op.get("summary", "").replace("_", " ")
            by_tag.setdefault(tag, []).append(f"| `{method.upper()}` | `{path}` | {summary} |")
    out = ["# API documentation", "",
           "Generated from the FastAPI OpenAPI schema (`python -m scripts.gen_docs`). Interactive docs: `/docs`.",
           "Auth: `Authorization: Bearer <token>` on everything except `/auth/*`, `/billing/plans`, `/media/file`, `/health`.",
           "Errors: JSON `{\"detail\": ...}`; 401 unauthenticated, 402 plan upgrade needed, 403 forbidden, 404 hidden/not found, 429 rate or quota limit, 503 integration not configured.", ""]
    for tag, rows in sorted(by_tag.items()):
        out += [f"## {tag}", "", "| Method | Path | Summary |", "|---|---|---|", *rows, ""]
    return "\n".join(out)


def schema_docs() -> str:
    out = ["# Database schema", "",
           "Generated from SQLAlchemy models (`python -m scripts.gen_docs`); migrations live in `backend/migrations`.",
           "PostgreSQL 16 with `pgvector` (profile embeddings) and optional `PostGIS`. Locations are stored only as coarse grid cells.", ""]
    for name, table in sorted(Base.metadata.tables.items()):
        out += [f"## `{name}`", "", "| Column | Type | Null | Notes |", "|---|---|---|---|"]
        for c in table.columns:
            notes = []
            if c.primary_key:
                notes.append("PK")
            for fk in c.foreign_keys:
                notes.append(f"FK → {fk.column.table.name}")
            if c.unique:
                notes.append("unique")
            out.append(f"| {c.name} | {str(c.type)} | {'yes' if c.nullable else 'no'} | {', '.join(notes)} |")
        extras = [f"unique({', '.join(x.name for x in con.columns)})" for con in table.constraints if con.__class__.__name__ == "UniqueConstraint"]
        extras += [f"index {i.name}({', '.join(x.name for x in i.columns)})" for i in table.indexes]
        if extras:
            out += ["", "Constraints/indexes: " + "; ".join(extras)]
        out.append("")
    return "\n".join(out)


if __name__ == "__main__":
    (ROOT / "API_DOCUMENTATION.md").write_text(api_docs(), encoding="utf-8")
    (ROOT / "DATABASE_SCHEMA.md").write_text(schema_docs(), encoding="utf-8")
    print("wrote API_DOCUMENTATION.md, DATABASE_SCHEMA.md")
