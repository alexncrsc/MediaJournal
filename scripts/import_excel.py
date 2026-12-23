"""Importă trackerul Excel în Media Journal, o singură dată.
Utilizare: uv run --no-project --with openpyxl python -I scripts/import_excel.py tracker.xlsm library.json [an]
Nu suprascrie o bibliotecă existentă."""
import datetime, json, os, sys, uuid
import openpyxl

KINDS = {"Seriale": "series", "Filme": "movie", "Jocuri": "game", "Anime": "anime", "Manga": "manga", "Cărți": "book"}

def text(v):
    return "" if v is None else str(v).strip()

def integer(v):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return None

def main():
    src, dst = sys.argv[1], sys.argv[2]
    year = int(sys.argv[3]) if len(sys.argv) > 3 else 2026
    wb = openpyxl.load_workbook(src, data_only=True)
    now = datetime.datetime.now(datetime.timezone.utc)
    items = []
    for sheet, kind in KINDS.items():
        rows = list(wb[sheet].iter_rows(values_only=True))
        head = next(i for i, r in enumerate(rows) if r[0] == "Titlu")
        for r in rows[head + 1:]:
            if not text(r[0]):
                continue
            c = dict(zip(rows[head], r))
            # Ordinea din Excel se păstrează la sortarea după data adăugării.
            stamp = (now + datetime.timedelta(seconds=len(items) - 1000)).strftime("%Y-%m-%dT%H:%M:%SZ")
            it = {"id": str(uuid.uuid4()).upper(), "kind": kind, "title": text(c["Titlu"]),
                  "status": text(c.get("Status")) or "Planned", "years": [year], "addedAt": stamp, "updatedAt": stamp,
                  "opinion": text(c.get("Părerea mea")), "notes": text(c.get("Observații") or c.get("Surse / Observații")),
                  "genres": [g.strip() for g in text(c.get("Gen")).split(",") if g.strip()],
                  "platform": text(c.get("Platformă")), "creator": text(c.get("Autor")), "volume": text(c.get("Serie / Volum"))}
            for key, col in (("rating", "Notă /10"), ("enjoyment", "Plăcere /5")):
                if c.get(col) is not None:
                    it[key] = float(c[col])
            for key, col in (("season", "Sezon curent"), ("episode", "Episoade văzute"), ("chapter", "Capitole citite"), ("page", "Pagini citite")):
                n = integer(c.get(col))
                if n is not None:
                    it[key] = n
            items.append(it)
    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    with open(dst, "x", encoding="utf8") as f:
        json.dump({"version": 1, "items": items}, f, ensure_ascii=False, indent=2)
    print(f"{len(items)} titluri importate în {dst}")

main()
