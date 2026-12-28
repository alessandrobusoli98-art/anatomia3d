#!/usr/bin/env python3
"""Aggancia all'albero «Anatomico» (partOf) le strutture che non ci sono.

    python3 -I tree-links.py anatomy.sqlite districts.json [--dry-run]

BodyParts3D collega con partOf solo metà delle sue strutture; le strutture
aggiunte (tendini, impronte, lobi polmonari, aponeurosi) non sono collegate
affatto. Il genitore si sceglie con dati già nell'atlante:
- porzioni tendinee e raccordi: il loro muscolo (relazione partOf);
- impronte di origine e inserzione: il muscolo o tendine di cui sono impronta;
- lobi polmonari: il polmone del loro lato;
- aponeurosi palmare e plantare: la mano o il piede del loro lato;
- tutto il resto: la regione del distretto calcolato dalla geometria
  (districts.json), come «arto superiore destro» o «torace».
I tendini entrano anche nell'albero «Per tipo», sotto «tendon».

Ogni nuovo collegamento si propaga nella tabella concept_meshes a tutti gli
antenati, perché toccare una regione nell'albero ne seleziona le geometrie;
mesh_descendants, che è il conteggio di quella tabella, si ricalcola.
"""
import collections
import json
import sqlite3
import sys

DB, DISTRICTS = sys.argv[1], sys.argv[2]
DRY = "--dry-run" in sys.argv
db = sqlite3.connect(DB)
districts = json.load(open(DISTRICTS))["entries"]

REGION = {("head", ""): "FMA7154", ("neck", ""): "FMA7155", ("thorax", ""): "FMA9576",
          ("abdomen", ""): "FMA9577", ("pelvis", ""): "FMA9578",
          ("upperLimb", "R"): "FMA7185", ("upperLimb", "L"): "FMA7186",
          ("lowerLimb", "R"): "FMA7187", ("lowerLimb", "L"): "FMA7188", ("lowerLimb", ""): "FMA7184"}
HAND = {2: "FMA9713", 1: "FMA9714"}
FOOT = {2: "FMA11343", 1: "FMA11344"}
LUNG = {2: "FMA7309", 1: "FMA7310"}
TENDON_TYPE = "FMA9721"

concepts = {r[0] for r in db.execute("select concept_id from concepts")}
for c in list(REGION.values()) + list(HAND.values()) + list(FOOT.values()) + list(LUNG.values()) + [TENDON_TYPE]:
    assert c in concepts, f"concetto assente: {c}"

has_part_parent = {r[0] for r in db.execute("select child from taxonomy where kind='partOf'")}
has_isa_parent = {r[0] for r in db.execute("select child from taxonomy where kind='isA'")}
mesh_of = dict(db.execute("select concept_id, mesh_index from structures where mesh_index is not null"))


def first_dst(cid, kind):
    for (d,) in db.execute("select dst from relations where src=? and kind=?", (cid, kind)):
        if d in concepts:
            return d
    return None


edges = []      # (parent, child, kind)
why = collections.Counter()
for cid, name, system, lat in db.execute("""select concept_id, name_en, system, laterality from structures
                                           where mesh_index is not null""").fetchall():
    if cid not in has_part_parent:
        parent = None
        if cid.startswith(("TD", "TB")):
            parent, reason = first_dst(cid, "partOf"), "muscolo"
        elif system == 18:
            parent, reason = first_dst(cid, "attachmentOf"), "muscolo dell'impronta"
        elif "lobe of" in name and "lung" in name:
            parent, reason = LUNG.get(lat), "polmone"
        elif "palmar aponeurosis" in name:
            parent, reason = HAND.get(lat), "mano"
        elif "plantar aponeurosis" in name:
            parent, reason = FOOT.get(lat), "piede"
        if parent is None:
            e = districts.get(cid)
            parent = REGION.get((e["district"], e["side"])) if e else None
            reason = "regione del distretto"
        if parent:
            edges.append((parent, cid, "partOf"))
            why[reason] += 1
        else:
            why["senza genitore"] += 1
    if cid.startswith(("TD", "TB")) and cid not in has_isa_parent:
        edges.append((TENDON_TYPE, cid, "isA"))
        why["tendine per tipo"] += 1

print("nuovi collegamenti:", len(edges), dict(why))
if DRY:
    sys.exit(0)

parents_of = collections.defaultdict(set)
for p, c, k in db.execute("select parent, child, kind from taxonomy"):
    parents_of[(c, k)].add(p)
for p, c, k in edges:
    parents_of[(c, k)].add(p)


def ancestors(cid, kind):
    seen, stack = set(), [cid]
    while stack:
        x = stack.pop()
        for p in parents_of.get((x, kind), ()):
            if p not in seen:
                seen.add(p)
                stack.append(p)
    return seen


with db:
    db.executemany("insert or ignore into taxonomy(parent, child, kind) values (?, ?, ?)", edges)
    # Ogni struttura è collegata almeno alla propria geometria.
    db.executemany("insert or ignore into concept_meshes(concept_id, mesh_index) values (?, ?)", list(mesh_of.items()))
    links = set()
    for p, c, k in edges:
        meshes = [r[0] for r in db.execute("select mesh_index from concept_meshes where concept_id=?", (c,))]
        for a in {p} | ancestors(p, k):
            for m in meshes:
                links.add((a, m))
    db.executemany("insert or ignore into concept_meshes(concept_id, mesh_index) values (?, ?)", sorted(links))
    db.execute("""update concepts set mesh_descendants =
                  (select count(distinct mesh_index) from concept_meshes m where m.concept_id = concepts.concept_id)""")
print("scritto:", len(links), "collegamenti concetto→geometria propagati agli antenati")
