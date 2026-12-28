# Pipeline del dataset (r9 → r14)

Ordine con cui l'atlante pubblicato è stato ottenuto da BodyParts3D 4.0 più
Z-Anatomy. Ogni passo è un comando di `a3dtool` (Sources/a3dtool/Commands/)
o uno script di questa cartella. I file di Z-Anatomy si scaricano da Zenodo
(doi:10.5281/zenodo.4953712) e si leggono con Blender 5 in modalità headless:

    blender -b Z-Anatomy.blend --python zanatomy/export-lungs.py -- lungs_raw.json

1. `a3dtool import-attachments` — impronte di origine/inserzione (r9).
2. `a3dtool split-tendons --min-mm 8 --exclude FMA22323,FMA51144,FMA51145` — porzioni tendinee (r9, r11).
3. `a3dtool import-structures --input lungs.json` — lobi polmonari da Z-Anatomy (r10); il JSON si prepara dall'output di `zanatomy/export-lungs.py` (vedi la sessione del 2026-11-05).
4. `sqlite3 anatomy.sqlite < footprint-fixes.sql` — correzioni verificate sulla geometria (lato del flessore breve del pollice, impronte di alluce e pollice, tendine calcaneale).
5. `python3 relabel-tendons.py anatomy.sqlite` — prossimale/distale secondo il tipo dell'impronta.
6. `a3dtool bridge-tendons --input bridge-specs.json --out gen.json` poi `import-structures --input gen.json` (solo i 4 raccordi: capo breve del bicipite, capo ulnare del FCU) (r12).
7. `a3dtool prune-duplicates --structure FMA67396 --members <dischi> --min-vertices 12` — la mesh «articular disk of symphysis» conteneva tutti i dischi (r12).
8. `zanatomy/export-epicranial-aponeurosis.py` + `import-structures` — galea (r13).
9. `python3 aponeurosis-specs.py anatomy.sqlite specs.json` → `a3dtool sheet-wrap --input specs.json --out sheets.json` → `import-structures` — aponeurosi plantare, palmare, lamina posteriore toracolombare (r14).
10. `zanatomy-muscles/` — 78 muscoli che BodyParts3D non ha (mimici, masticatori, gran dorsale, parete addominale, multifido, quadrato dei lombi, piede), deformati sul nostro scheletro: vedi il README di quella cartella (r17).
11. `python3 apply-curated.py anatomy.sqlite` — dopo ogni correzione di `curated_it_la.tsv`: le schede curate entrano nel database solo all'import, e questo passo le riporta su un atlante già costruito (7 novembre 2026: soleo nella loggia posteriore superficiale e altre 12 voci). Le schede inglesi le legge `export-web`.
12. Dopo ogni modifica alla geometria: `a3dtool districts`, `a3dtool full-detail`, `a3dtool junctions`, `a3dtool refresh-manifest`, `a3dtool pack-dataset --revision N`, `a3dtool export-web --out web/public --lod 1`, `Scripts/export-districts.sh`, e gli strati della sequenza iniziale (vedi `export-hero.sh`).

13. Pubblicazione: `Scripts/release-atlas.sh N` prepara archivio, catalogo firmato e dati del sito dalla stessa revisione e li verifica (`check-data.mjs`, test); con `--publish` crea la release `dataset-rN`, pubblica il sito e lancia `web/scripts/smoke.mjs`.

## Firma del catalogo

Dalla versione 1.0.6 l'app installa un atlante solo se `catalog.json` porta una
firma Ed25519 valida (`catalog.json.sig`) per la chiave pubblica scritta in
`Sources/AnatomyCore/CatalogSignature.swift`. La chiave privata sta in
`~/.config/anatomy3d/catalog-signing.key`, fuori dal repository e dal server:
va conservata anche in un posto sicuro (gestore di password, chiavetta
cifrata), perché senza non si possono più pubblicare aggiornamenti per le app
già distribuite. `pack-dataset` firma da solo; dopo una modifica a mano del
catalogo serve `a3dtool sign-catalog`.

Note, segnalibri e viste salvate vivono in `userdata.sqlite`, separato
dall'atlante: `pack-dataset` toglie comunque dalla copia archiviata qualsiasi
dato utente rimasto nel database di chi pubblica.

I backup dei dataset intermedi stanno in `~/Library/Application Support/Anatomy3DPro/backup-r*`.
