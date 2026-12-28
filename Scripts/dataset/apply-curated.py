#!/usr/bin/env python3
"""Riapplica i contenuti redazionali a un atlante già costruito.

Le schede curate (Sources/AnatomyImport/Resources/curated_it_la.tsv) entrano
nel database al momento dell'import di BodyParts3D: correggerle nel file non
cambia un atlante esistente, che nel frattempo ha accumulato tutti i passi
della pipeline. Questo script copia i soli campi descrittivi (descrizione,
funzione, origine, inserzione, innervazione, vascolarizzazione, nota clinica)
sulle strutture che la tabella riconosce, con la stessa regola dell'import:
chiave = identificativo, oppure nome inglese senza i termini di lato.
I nomi restano quelli dell'atlante. Le schede inglesi si leggono al momento
di `a3dtool export-web` e non hanno bisogno di questo passo.

    python3 apply-curated.py anatomy.sqlite [curated_it_la.tsv]
"""
import sqlite3
import sys
from pathlib import Path

FIELDS = ["description", "function", "origin", "insertion", "innervation", "blood_supply", "clinical"]


def normalize(name: str) -> str:
    words = f" {name.lower()} "
    for w in (" right ", " left "):
        while w in words:
            words = words.replace(w, " ")
    return " ".join(words.split())


def load(tsv: Path) -> dict:
    table, columns = {}, None
    for line in tsv.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if columns is None:
            columns = parts
            continue
        row = {c: (parts[i].strip() if i < len(parts) else "") for i, c in enumerate(columns)}
        if not any(row.get(f) for f in FIELDS):
            continue
        table[normalize(row["key"])] = row
        table[row["key"].lower()] = row
    return table


def main() -> None:
    db = sys.argv[1]
    tsv = Path(sys.argv[2]) if len(sys.argv) > 2 else \
        Path(__file__).resolve().parents[2] / "Sources/AnatomyImport/Resources/curated_it_la.tsv"
    table = load(tsv)
    con = sqlite3.connect(db)
    changed = 0
    for cid, name_en, *current in con.execute(f"SELECT concept_id, name_en, {', '.join(FIELDS)} FROM structures"):
        row = table.get(cid.lower()) or table.get(normalize(name_en))
        if not row:
            continue
        # Un campo vuoto nella tabella non cancella quello dell'atlante, come all'import.
        new = [row.get(f) or old for f, old in zip(FIELDS, current)]
        if new != current:
            con.execute(f"UPDATE structures SET {', '.join(f + ' = ?' for f in FIELDS)} WHERE concept_id = ?",
                        (*new, cid))
            diff = [f for f, a, b in zip(FIELDS, current, new) if a != b]
            print(f"{cid} {name_en}: {', '.join(diff)}")
            changed += 1
    con.commit()
    print(f"strutture aggiornate: {changed}")


if __name__ == "__main__":
    main()
