from jinja2 import Template

_TEMPLATE = Template("""
<!doctype html>
<html lang="ru">
<head>
  <meta charset="utf-8" />
  <title>Metadata Report</title>
  <style>
    body { font-family: Arial, sans-serif; margin: 24px; }
    h1,h2 { margin: 0.3em 0; }
    .muted { color: #666; }
    table { border-collapse: collapse; width: 100%; margin: 12px 0 24px; }
    th, td { border: 1px solid #ddd; padding: 8px; vertical-align: top; }
    th { background: #f5f5f5; text-align: left; }
    code { background: #f6f6f6; padding: 1px 4px; border-radius: 4px; }
  </style>
</head>
<body>
  <h1>Отчёт по метаданным PostgreSQL</h1>
  <p class="muted">
    База: <b>{{ meta.db.db }}</b> · Пользователь: <b>{{ meta.db.current_user }}</b><br/>
    Версия: <code>{{ meta.db.version }}</code>
  </p>

  <h2>Схемы</h2>
  <ul>
    {% for s in meta.schemas %}
      <li>{{ s.schema_name }}</li>
    {% endfor %}
  </ul>

  <h2>Таблицы</h2>
  <table>
    <tr><th>Схема</th><th>Таблица</th><th>RLS</th></tr>
    {% for t in meta.objects.tables %}
      <tr>
        <td>{{ t.schema_name }}</td>
        <td>{{ t.table_name }}</td>
        <td>{% if t.rls_enabled %}ON{% else %}OFF{% endif %}</td>
      </tr>
    {% endfor %}
  </table>

  <h2>Представления (Views)</h2>
  <table>
    <tr><th>Схема</th><th>View</th></tr>
    {% for v in meta.objects.views %}
      <tr><td>{{ v.schema_name }}</td><td>{{ v.view_name }}</td></tr>
    {% endfor %}
  </table>

  <h2>Функции / Процедуры</h2>
  <table>
    <tr><th>Схема</th><th>Имя</th><th>Тип</th><th>Язык</th><th>Security definer</th><th>Сигнатура</th></tr>
    {% for r in meta.objects.routines %}
      <tr>
        <td>{{ r.schema_name }}</td>
        <td>{{ r.name }}</td>
        <td>{{ r.kind }}</td>
        <td>{{ r.language }}</td>
        <td>{{ "YES" if r.security_definer else "NO" }}</td>
        <td><code>{{ r.name }}({{ r.args }})</code></td>
      </tr>
    {% endfor %}
  </table>

  <h2>Анализ</h2>
  <h3>Таблицы без PK</h3>
  <ul>
    {% for t in meta.analysis.tables_without_pk %}
      <li>{{ t.schema_name }}.{{ t.table_name }}</li>
    {% else %}
      <li class="muted">нет</li>
    {% endfor %}
  </ul>

  <h3>RLS таблицы</h3>
  <table>
    <tr><th>Таблица</th><th>FORCE</th><th>Политик</th></tr>
    {% for x in meta.analysis.rls_tables %}
      <tr><td>{{ x.schema }}.{{ x.table }}</td><td>{{ x.rls_forced }}</td><td>{{ x.policies }}</td></tr>
    {% else %}
      <tr><td colspan="3" class="muted">нет</td></tr>
    {% endfor %}
  </table>

</body>
</html>
""")

def render_html_report(meta: dict) -> str:
    return _TEMPLATE.render(meta=meta)
