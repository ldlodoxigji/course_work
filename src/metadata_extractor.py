from __future__ import annotations
from typing import Any, Dict, List, Optional, Tuple
import psycopg

def _fetchall(conn: psycopg.Connection, sql: str, params: Tuple[Any, ...] = ()) -> List[Dict[str, Any]]:
    with conn.cursor(row_factory=psycopg.rows.dict_row) as cur:
        cur.execute(sql, params)
        return list(cur.fetchall())

def extract_all_metadata(conninfo: str, include_schemas: Optional[List[str]] = None) -> Dict[str, Any]:
    include_schemas = include_schemas or ["public"]
    with psycopg.connect(conninfo) as conn:
        conn.execute("SET statement_timeout = '10s'")

        db_info = _fetchall(conn, """
            SELECT current_database() AS db, version() AS version, current_user AS current_user
        """)[0]

        schemas = _fetchall(conn, """
            SELECT nspname AS schema_name
            FROM pg_namespace
            WHERE nspname = ANY(%s)
            ORDER BY 1
        """, (include_schemas,))

        tables = _fetchall(conn, """
            SELECT
              n.nspname AS schema_name,
              c.relname AS table_name,
              c.relrowsecurity AS rls_enabled,
              c.relforcerowsecurity AS rls_forced
            FROM pg_class c
            JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE c.relkind = 'r'
              AND n.nspname = ANY(%s)
            ORDER BY 1,2
        """, (include_schemas,))

        views = _fetchall(conn, """
            SELECT n.nspname AS schema_name, c.relname AS view_name
            FROM pg_class c
            JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE c.relkind = 'v'
              AND n.nspname = ANY(%s)
            ORDER BY 1,2
        """, (include_schemas,))

        types = _fetchall(conn, """
            SELECT n.nspname AS schema_name, t.typname AS type_name, t.typtype
            FROM pg_type t
            JOIN pg_namespace n ON n.oid = t.typnamespace
            WHERE n.nspname = ANY(%s)
              AND t.typtype IN ('e','c','d') -- enum/comp/domain
            ORDER BY 1,2
        """, (include_schemas,))

        # Колонки по таблицам
        columns = _fetchall(conn, """
            SELECT
              table_schema,
              table_name,
              column_name,
              ordinal_position,
              data_type,
              udt_name,
              is_nullable,
              column_default
            FROM information_schema.columns
            WHERE table_schema = ANY(%s)
            ORDER BY table_schema, table_name, ordinal_position
        """, (include_schemas,))

        # Constraints (PK/UK/FK/Check)
        constraints = _fetchall(conn, """
            SELECT
              n.nspname AS schema_name,
              c.relname AS table_name,
              con.conname AS constraint_name,
              con.contype AS constraint_type, -- p/u/f/c
              pg_get_constraintdef(con.oid, true) AS definition
            FROM pg_constraint con
            JOIN pg_class c ON c.oid = con.conrelid
            JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = ANY(%s)
            ORDER BY 1,2,3
        """, (include_schemas,))

        indexes = _fetchall(conn, """
            SELECT
              n.nspname AS schema_name,
              t.relname AS table_name,
              i.relname AS index_name,
              ix.indisunique AS is_unique,
              ix.indisprimary AS is_primary,
              pg_get_indexdef(i.oid) AS index_def
            FROM pg_index ix
            JOIN pg_class t ON t.oid = ix.indrelid
            JOIN pg_class i ON i.oid = ix.indexrelid
            JOIN pg_namespace n ON n.oid = t.relnamespace
            WHERE n.nspname = ANY(%s)
            ORDER BY 1,2,3
        """, (include_schemas,))

        routines = _fetchall(conn, """
            SELECT
              n.nspname AS schema_name,
              p.proname AS name,
              CASE p.prokind WHEN 'f' THEN 'function' WHEN 'p' THEN 'procedure' ELSE p.prokind::text END AS kind,
              l.lanname AS language,
              p.prosecdef AS security_definer,
              p.provolatile AS volatility, -- i/s/v
              pg_get_function_identity_arguments(p.oid) AS args,
              pg_get_function_result(p.oid) AS result_type,
              pg_get_functiondef(p.oid) AS definition
            FROM pg_proc p
            JOIN pg_namespace n ON n.oid = p.pronamespace
            JOIN pg_language l ON l.oid = p.prolang
            WHERE n.nspname = ANY(%s)
            ORDER BY 1,2
        """, (include_schemas,))

        triggers = _fetchall(conn, """
            SELECT
              ns.nspname AS schema_name,
              c.relname AS table_name,
              t.tgname AS trigger_name,
              pg_get_triggerdef(t.oid, true) AS definition
            FROM pg_trigger t
            JOIN pg_class c ON c.oid = t.tgrelid
            JOIN pg_namespace ns ON ns.oid = c.relnamespace
            WHERE NOT t.tgisinternal
              AND ns.nspname = ANY(%s)
            ORDER BY 1,2,3
        """, (include_schemas,))

        policies = _fetchall(conn, """
            SELECT
              ns.nspname AS schema_name,
              c.relname AS table_name,
              pol.polname AS policy_name,
              pol.polcmd AS command, -- r/a/w/d/*
              pg_get_expr(pol.polqual, pol.polrelid) AS using_expr,
              pg_get_expr(pol.polwithcheck, pol.polrelid) AS check_expr,
              array_to_string(pol.polroles::regrole[], ', ') AS roles
            FROM pg_policy pol
            JOIN pg_class c ON c.oid = pol.polrelid
            JOIN pg_namespace ns ON ns.oid = c.relnamespace
            WHERE ns.nspname = ANY(%s)
            ORDER BY 1,2,3
        """, (include_schemas,))

        # Привилегии (упрощённо: what is granted on tables/views)
        table_privs = _fetchall(conn, """
            SELECT
              table_schema,
              table_name,
              grantee,
              privilege_type
            FROM information_schema.table_privileges
            WHERE table_schema = ANY(%s)
            ORDER BY 1,2,3,4
        """, (include_schemas,))

    meta = {
        "db": db_info,
        "schemas": schemas,
        "objects": {
            "tables": tables,
            "views": views,
            "types": types,
            "columns": columns,
            "constraints": constraints,
            "indexes": indexes,
            "routines": routines,
            "triggers": triggers,
            "policies": policies,
            "table_privileges": table_privs,
        },
        "analysis": analyze_metadata(tables, constraints, indexes, policies),
    }
    return meta

def analyze_metadata(tables, constraints, indexes, policies) -> Dict[str, Any]:
    # 1) таблицы без PK
    pk_by_table = set()
    for c in constraints:
        if c["constraint_type"] == "p":
            pk_by_table.add((c["schema_name"], c["table_name"]))
    tables_wo_pk = [
        t for t in tables
        if (t["schema_name"], t["table_name"]) not in pk_by_table
    ]

    # 2) FK без индекса на referencing колонках (приближённо)
    # Для простоты: считаем “подозрительным”, если есть FK, но нет индекса с тем же префиксом колонки.
    # Точно можно распарсить conkey+pg_attribute и сравнить с pg_index.indkey.
    fk_tables = set()
    for c in constraints:
        if c["constraint_type"] == "f":
            fk_tables.add((c["schema_name"], c["table_name"]))
    fk_tables_without_any_index = []
    idx_by_table = {(i["schema_name"], i["table_name"]) for i in indexes}
    for st in fk_tables:
        if st not in idx_by_table:
            fk_tables_without_any_index.append({"schema": st[0], "table": st[1]})

    # 3) где включён RLS + сколько политик
    pol_count = {}
    for p in policies:
        key = (p["schema_name"], p["table_name"])
        pol_count[key] = pol_count.get(key, 0) + 1
    rls_summary = []
    for t in tables:
        if t["rls_enabled"]:
            key = (t["schema_name"], t["table_name"])
            rls_summary.append({
                "schema": t["schema_name"],
                "table": t["table_name"],
                "rls_forced": t["rls_forced"],
                "policies": pol_count.get(key, 0),
            })

    return {
        "tables_without_pk": tables_wo_pk,
        "fk_tables_without_any_index": fk_tables_without_any_index,
        "rls_tables": rls_summary,
    }
