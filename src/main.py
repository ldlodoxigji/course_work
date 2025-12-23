import json
import os
from pathlib import Path
from rich import print

from metadata_extractor import extract_all_metadata
from report_generator import render_html_report

def pg_conninfo() -> str:
    host = os.getenv("PGHOST", "localhost")
    port = os.getenv("PGPORT", "5432")
    db = os.getenv("PGDATABASE", "postgres")
    user = os.getenv("PGUSER", "postgres")
    password = os.getenv("PGPASSWORD", "")
    # psycopg3 понимает conninfo строку
    parts = [f"host={host}", f"port={port}", f"dbname={db}", f"user={user}"]
    if password:
        parts.append(f"password={password}")
    return " ".join(parts)

def main():
    out_dir = Path("reports")
    out_dir.mkdir(exist_ok=True)

    print("[bold]Подключаюсь к PostgreSQL...[/bold]")
    meta = extract_all_metadata(pg_conninfo(), include_schemas=["public"])

    json_path = out_dir / "metadata.json"
    json_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"[green]OK[/green] Метаданные сохранены: {json_path}")

    html = render_html_report(meta)
    html_path = out_dir / "report.html"
    html_path.write_text(html, encoding="utf-8")
    print(f"[green]OK[/green] HTML отчёт сохранён: {html_path}")

if __name__ == "__main__":
    main()
