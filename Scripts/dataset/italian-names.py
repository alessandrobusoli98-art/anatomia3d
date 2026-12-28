#!/usr/bin/env python3
"""Nomi italiani mancanti, da Wikidata (CC0), con la provenienza di ogni nome.

    python3 -I italian-names.py anatomy.sqlite wikidata-fma-labels-2026-11-05.csv [--dry-run]

Wikidata collega i propri elementi alla Foundation Model of Anatomy con la
proprietà P1402; l'istantanea usata sta accanto a questo script. Le regole,
dalla più diretta alla più composta:

1. «wikidata»: l'elemento ha lo stesso ID FMA della struttura e una sola
   etichetta italiana.
2. «composto»: la struttura è il lato destro o sinistro di un concetto
   (tassonomia isA del dataset, stesso nome inglese tolto il lato) che su
   Wikidata ha l'etichetta italiana; si aggiunge il lato, concordato con il
   genere della parola principale, come per i nomi delle schede curate.
3. «composto»: famiglie numerate (coste, vertebre toraciche e cervicali,
   dischi intervertebrali, metacarpi, metatarsi, falangi) dall'etichetta
   Wikidata del concetto generico più ordinale e dito.
4. «composto»: porzioni tendinee e impronte, con il formato già in uso
   («tendine distale di …», «origine di … su …»), quando muscolo e osso
   hanno ora un nome italiano.

Si salta tutto ciò che non si può comporre senza indovinare: etichette al
plurale, parole principali di genere incerto, concetti generici senza
etichetta italiana. Quelle strutture restano senza nome, e l'app lo dichiara.
"""
import collections
import csv
import re
import sqlite3
import sys

DB, CSV = sys.argv[1], sys.argv[2]
DRY = "--dry-run" in sys.argv
db = sqlite3.connect(DB)

# --- Wikidata -----------------------------------------------------------
it = collections.defaultdict(set)
for r in csv.DictReader(open(CSV, encoding="utf-8")):
    if r["it"]:
        it["FMA" + r["fma"].strip()].add(r["it"].strip())


def wd(fma):
    """Etichetta italiana unica di un ID FMA, con l'iniziale minuscola
    quando è solo una maiuscola d'inizio frase («Arteria …» → «arteria …»)."""
    labels = it.get(fma, set())
    if len(labels) != 1:
        return None
    label = next(iter(labels))
    if "(" in label or not label:
        return None
    if len(label) > 1 and label[0].isupper() and label[1].islower():
        label = label[0].lower() + label[1:]
    return label


FEMININE = {
    "arteria", "vena", "ghiandola", "cornea", "sclera", "coroide", "area", "amigdala", "capsula",
    "stria", "cartilagine", "circonvoluzione", "falange", "costa", "vertebra", "parte", "radice",
    "superficie", "porzione", "articolazione", "membrana", "fascia", "lamina", "valvola", "vescica",
    "tuba", "ovaia", "tonsilla", "retina", "iride", "pupilla", "palpebra", "aponeurosi", "sinfisi",
    "apofisi", "epifisi", "diafisi", "ipofisi", "fossa", "cavità", "tuberosità", "estremità", "base",
    "parete", "regione", "lingula", "cisterna", "fessura", "scissura", "vallecola", "ansa", "rete",
    "corteccia", "sostanza", "commessura", "fimbria", "uvula", "vagina", "prostata", "uretra",
    "mammella", "milza", "cistifellea", "colecisti", "tiroide", "paratiroide", "coana", "orbita",
    "pelvi",
}
MASCULINE = {
    "muscolo", "osso", "giro", "lobo", "uretere", "surrene", "epididimo", "talamo", "tronco", "arco",
    "ganglio", "cornetto", "cristallino", "sacco", "paraippocampo", "putamen", "globo", "collicolo",
    "ventricolo", "bronco", "nervo", "legamento", "tendine", "rene", "polmone", "testicolo", "dotto",
    "canale", "plesso", "ramo", "seno", "condotto", "nucleo", "corpo", "lobulo", "fegato", "pancreas",
    "cuore", "atrio", "setto", "solco", "tratto", "fascicolo", "peduncolo", "verme", "uncus", "ponte",
    "midollo", "cervelletto", "ippocampo", "claustro", "caudato", "pallido", "cingolo", "precuneo",
    "cuneo", "opercolo", "menisco", "disco", "labbro", "padiglione", "timo", "esofago", "stomaco",
    "duodeno", "digiuno", "ileo", "colon", "cieco", "retto", "metacarpo", "metatarso", "dente",
}
PLURAL = {"vene", "arterie", "cartilagini", "muscoli", "ossa", "nervi", "vertebre", "coste", "legamenti",
          "tendini", "ghiandole", "falangi", "dita", "denti", "linfonodi", "rami", "lobi", "vasi"}


# Maschili in -a: la desinenza da sola li farebbe femminili.
MASCULINE_A = {"diaframma", "sistema", "derma", "stoma", "plasma", "trauma", "ematoma", "condiloma",
               "papilloma", "fibroma", "carcinoma", "glaucoma", "eczema", "edema", "enfisema", "tema"}


def plural(label):
    """Parola principale al plurale: «vene …», «dotti …». Un nome singolare
    in -i fra quelli dell'anatomia è greco (sinfisi, ipofisi) o «pelvi»."""
    w = label.split()[0].lower()
    return w in PLURAL or (w.endswith("i") and w not in FEMININE and w not in MASCULINE)


FALLBACK = collections.Counter()


def gender(label):
    w = label.split()[0].lower()
    if plural(label):
        return None
    if w in MASCULINE_A:
        return "m"
    if w in FEMININE:
        return "f"
    if w in MASCULINE:
        return "m"
    if w.endswith("a"):
        FALLBACK[w] += 1
        return "f"
    if w.endswith("o"):
        FALLBACK[w] += 1
        return "m"
    return None


def with_side(label, lat, g=None):
    """Aggiunge il lato in fondo, concordato con la parola principale."""
    if lat not in (1, 2):
        return label
    g = g or gender(label)
    if g is None:
        return None
    word = {("m", 2): "destro", ("f", 2): "destra", ("m", 1): "sinistro", ("f", 1): "sinistra"}[(g, lat)]
    return f"{label} {word}"


SIDE = re.compile(r"\b(right|left)\b ?")


def strip(n):
    return re.sub(r"\s+", " ", SIDE.sub("", n)).strip()


def side_of(n):
    tokens = re.findall(r"[a-z]+", n.lower())
    return 2 if "right" in tokens else (1 if "left" in tokens else 0)


# --- Famiglie numerate --------------------------------------------------
def need(fma):
    label = wd(fma)
    if not label:
        sys.exit(f"Wikidata non ha più l'etichetta italiana di {fma}: aggiornare la tabella delle famiglie.")
    return label


VOC = {
    "rib": need("FMA7574"), "thoracic vertebra": need("FMA9139"), "cervical vertebra": need("FMA9915"),
    "disc": need("FMA10446"), "metacarpal": need("FMA9612"), "metatarsal": need("FMA71340"),
    "distal": need("FMA321958"), "middle": need("FMA75817"), "proximal": need("FMA75816"),
    "index finger": need("FMA24946"), "middle finger": need("FMA24947"), "ring finger": need("FMA24948"),
    "little finger": need("FMA24949"), "thumb": need("FMA24938"), "big toe": need("FMA25047"),
    "toe": need("FMA25046"),
}
ORD = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
       "eleventh", "twelfth"]
ORD_M = ["primo", "secondo", "terzo", "quarto", "quinto", "sesto", "settimo", "ottavo", "nono", "decimo",
         "undicesimo", "dodicesimo"]
ORD_F = [o[:-1] + "a" for o in ORD_M]
ORDS = "|".join(ORD)


def of(noun):
    """Preposizione articolata «di» davanti a un nome: dell'/del/dello."""
    w = noun.split()[0].lower()
    if w[0] in "aeiou":
        return "dell'" + noun
    if w.startswith(("s", "z", "gn", "ps", "x")) and len(w) > 1 and w[1] not in "aeiou" or w.startswith("z"):
        return "dello " + noun
    return "del " + noun


def digit(name):
    if name.endswith("finger"):
        return VOC[name]
    if name.endswith("thumb"):
        return VOC["thumb"]
    if name == "big toe":
        return VOC["big toe"]
    n = {"second": 1, "third": 2, "fourth": 3, "little": 4}[name.split()[0]]
    return f"{ORD_M[n]} {VOC['toe']}"


def family(n):
    m = re.fullmatch(rf"({ORDS}) rib", n)
    if m:
        return f"{ORD_F[ORD.index(m[1])]} {VOC['rib']}", "f"
    m = re.fullmatch(rf"({ORDS}) (thoracic|cervical) vertebra", n)
    if m:
        return f"{ORD_F[ORD.index(m[1])]} {VOC[m[2] + ' vertebra']}", "f"
    m = re.fullmatch(rf"intervertebral disk of ({ORDS}) (thoracic|cervical) vertebra", n)
    if m:
        return f"{VOC['disc']} della {ORD_F[ORD.index(m[1])]} {VOC[m[2] + ' vertebra']}", "m"
    m = re.fullmatch(rf"({ORDS}) (metacarpal|metatarsal) bone", n)
    if m:
        return f"{ORD_M[ORD.index(m[1])]} {VOC[m[2]]}", "m"
    m = re.fullmatch(r"(distal|middle|proximal) phalanx of (index finger|middle finger|ring finger|little finger|thumb|big toe|second toe|third toe|fourth toe|little toe)", n)
    if m:
        return f"{VOC[m[1]]} {of(digit(m[2]))}", "f"
    return None


# --- Assegnazione ---------------------------------------------------------
names = dict(db.execute("select concept_id, name_en from concepts"))
parents = collections.defaultdict(list)
for p, c in db.execute("select parent, child from taxonomy where kind='isA'"):
    parents[c].append(p)

assigned = {}   # concept_id -> (nome, fonte, nota)


def propose(cid, name_en, lat):
    if cid in it and wd(cid) and not plural(wd(cid)):
        return wd(cid), "wikidata", f"etichetta italiana dell'elemento Wikidata con FMA {cid[3:]}"
    base = strip(name_en).lower()
    for p in parents.get(cid, []):
        label = wd(p)
        if label and names.get(p, "").lower() == base:
            named = with_side(label, lat)
            if named:
                return named, "derived", f"etichetta Wikidata di {p} ({names[p]}) con il lato"
    fam = family(base)
    if fam:
        named = with_side(fam[0], lat, fam[1])
        if named:
            return named, "derived", "composto da etichette Wikidata (ossa, dita) con ordinale e lato"
    return None


rows = db.execute("""select concept_id, name_en, laterality from structures
                     where mesh_index is not null and (name_it is null or name_it='')
                     and concept_id like 'FMA%'""").fetchall()
for cid, n, lat in rows:
    p = propose(cid, n, lat)
    if p:
        assigned[cid] = p

# Concetti dell'albero senza geometria: stesse regole, lato dal nome inglese.
for cid, n, nit in db.execute("select concept_id, name_en, name_it from concepts where concept_id like 'FMA%'").fetchall():
    if nit or cid in assigned:
        continue
    p = propose(cid, n, side_of(n))
    if p:
        assigned[cid] = p


def it_name(cid):
    if cid in assigned:
        return assigned[cid][0]
    r = db.execute("select name_it from structures where concept_id=?", (cid,)).fetchone()
    if r and r[0]:
        return r[0]
    r = db.execute("select name_it from concepts where concept_id=?", (cid,)).fetchone()
    return r[0] if r and r[0] else None


# Porzioni tendinee e impronte, con il formato già in uso.
for cid, n in db.execute("""select concept_id, name_en from structures where (concept_id like 'TD%')
                            and (name_it is null or name_it='')""").fetchall():
    m = re.match(r"(proximal|distal) tendon of ", n)
    muscle = db.execute("select dst from relations where src=? and kind='partOf'", (cid,)).fetchone()
    mit = it_name(muscle[0]) if muscle else None
    if m and mit:
        assigned[cid] = (f"tendine {'prossimale' if m[1] == 'proximal' else 'distale'} di {mit}", "derived",
                         "composto dal nome italiano del muscolo")
for cid, n, desc in db.execute("""select concept_id, name_en, description from structures
                                  where system=18 and (name_it is null or name_it='')""").fetchall():
    kind = "origine" if (desc or "").startswith("Area di origine") else "inserzione"
    targets = [r[0] for r in db.execute("select dst from relations where src=? and kind='attachmentOf'", (cid,))]
    mits = [it_name(t) for t in targets if it_name(t)]
    host = db.execute("select dst from relations where src=? and kind='attachesTo'", (cid,)).fetchone()
    hit = it_name(host[0]) if host else None
    if mits:
        assigned[cid] = (f"{kind} di {mits[0]}" + (f" su {hit}" if hit else ""), "derived",
                         "composto dai nomi italiani di muscolo e osso")

count = collections.Counter(src for _, src, _ in assigned.values())
mesh = {r[0] for r in db.execute("select concept_id from structures where mesh_index is not null")}
in_mesh = collections.Counter(src for cid, (_, src, _) in assigned.items() if cid in mesh)
print(f"nomi assegnati: {len(assigned)} ({dict(count)}); di cui a strutture con geometria: {dict(in_mesh)}")
for cid in list(assigned)[:0]:
    pass
if DRY:
    print("genere dedotto dalla sola desinenza:", dict(FALLBACK))
    import random
    random.seed(4)
    for cid in random.sample(sorted(assigned), 30):
        print(f"  {names.get(cid) or db.execute('select name_en from structures where concept_id=?', (cid,)).fetchone()[0]}  →  {assigned[cid][0]}  [{assigned[cid][1]}]")
    sys.exit(0)

db.execute("""CREATE TABLE IF NOT EXISTS field_sources(
    concept_id TEXT NOT NULL, field TEXT NOT NULL, source TEXT NOT NULL, note TEXT,
    PRIMARY KEY(concept_id, field))""")
with db:
    for cid, (name, src, note) in assigned.items():
        db.execute("update structures set name_it=? where concept_id=? and (name_it is null or name_it='')", (name, cid))
        db.execute("update concepts set name_it=? where concept_id=? and (name_it is null or name_it='')", (name, cid))
        db.execute("insert or replace into field_sources values (?, 'name_it', ?, ?)", (cid, src, note))
print("scritto. Ricordare: a3dtool reindex-search")
