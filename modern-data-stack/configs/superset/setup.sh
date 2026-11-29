#!/bin/bash
set -e

# Inicializa o banco
superset db upgrade || true

# Cria o admin (ignora se já existir)
superset fab create-admin --username admin --firstname Admin --lastname User --email admin@localhost --password impacta2025 || true

# Inicializa roles e permissões
superset init

# Importa os dashboards versionados em configs/superset/dashboards, um por pasta: "Recompra do
# varejo" (gold) e "Acompanhamento do streaming" (bronze), com a conexão Lakehouse (Trino), os
# datasets e os gráficos. A importação atualiza gráficos e datasets, mas não sobrescreve uma
# conexão que já existe (veja o passo seguinte).
for dir in /app/dashboards/*/; do
  name=$(basename "$dir")
  python - "$dir" "$name" <<'PY'
import os, sys, zipfile
src, name = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(f"/tmp/{name}.zip", "w") as bundle:
    for root, _, files in os.walk(src):
        for file in files:
            path = os.path.join(root, file)
            bundle.write(path, os.path.join(name, os.path.relpath(path, src)))
PY
  superset import-dashboards -p "/tmp/$name.zip" -u admin || echo "Dashboard $name não importado; veja o log acima."
done

# A importação não sobrescreve uma conexão que já existe: uma conexão criada numa subida anterior mantém
# a configuração antiga. Por isso, a cada subida, liga o seletor de catálogo do SQL Lab (sales_db,
# bronze, silver e gold) na conexão Lakehouse.
python - <<'PY'
import json
from superset.app import create_app

app = create_app()
with app.app_context():
    from superset import db
    from superset.models.core import Database

    database = db.session.query(Database).filter_by(database_name="Lakehouse").one_or_none()
    if database is None:
        print("Conexão Lakehouse não encontrada; o seletor de catálogo não foi ligado.")
    else:
        extra = json.loads(database.extra or "{}")
        if not extra.get("allow_multi_catalog"):
            extra["allow_multi_catalog"] = True
            database.extra = json.dumps(extra)
            db.session.commit()
            print("Seletor de catálogo ligado na conexão Lakehouse.")
PY

# Inicia o superset
superset run -h 0.0.0.0 -p 8088
