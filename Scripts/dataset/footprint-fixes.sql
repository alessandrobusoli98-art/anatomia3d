BEGIN;
CREATE TEMP TABLE fpb AS SELECT concept_id, name_en, name_it, name_la, synonyms, laterality FROM structures WHERE concept_id IN ('FMA37388','FMA37389');
UPDATE structures SET name_en=(SELECT name_en FROM fpb WHERE concept_id='FMA37389'), name_it=(SELECT name_it FROM fpb WHERE concept_id='FMA37389'), name_la=(SELECT name_la FROM fpb WHERE concept_id='FMA37389'), synonyms=(SELECT synonyms FROM fpb WHERE concept_id='FMA37389'), laterality=(SELECT laterality FROM fpb WHERE concept_id='FMA37389'),
  description=COALESCE(description,'') || ' Nota: nel dataset BodyParts3D questa mesh porta l''etichetta del lato opposto; nome e lato sono stati corretti in base alla posizione (sta nella mano con il primo metacarpo di questo lato).' WHERE concept_id='FMA37388';
UPDATE structures SET name_en=(SELECT name_en FROM fpb WHERE concept_id='FMA37388'), name_it=(SELECT name_it FROM fpb WHERE concept_id='FMA37388'), name_la=(SELECT name_la FROM fpb WHERE concept_id='FMA37388'), synonyms=(SELECT synonyms FROM fpb WHERE concept_id='FMA37388'), laterality=(SELECT laterality FROM fpb WHERE concept_id='FMA37388'),
  description=COALESCE(description,'') || ' Nota: nel dataset BodyParts3D questa mesh porta l''etichetta del lato opposto; nome e lato sono stati corretti in base alla posizione (sta nella mano con il primo metacarpo di questo lato).' WHERE concept_id='FMA37389';
UPDATE concepts SET name_en=(SELECT name_en FROM structures WHERE concept_id='FMA37388'), name_it=(SELECT name_it FROM structures WHERE concept_id='FMA37388') WHERE concept_id='FMA37388';
UPDATE concepts SET name_en=(SELECT name_en FROM structures WHERE concept_id='FMA37389'), name_it=(SELECT name_it FROM structures WHERE concept_id='FMA37389') WHERE concept_id='FMA37389';
UPDATE relations SET dst='FMA37389' WHERE kind='attachmentOf' AND src IN ('ZAF6B074','ZA333934');
UPDATE relations SET dst='FMA37388' WHERE kind='attachmentOf' AND src='ZA1A344C';
-- Tendine calcaneale: tendine comune del tricipite surale, già nel dataset.
DELETE FROM relations WHERE kind='attachmentOf' AND src IN ('ZA30AF6E','ZA6DA7A0');
INSERT OR IGNORE INTO relations(src,dst,kind,source) VALUES
 ('ZA30AF6E','FMA258847','attachmentOf','dataset'),('ZA6DA7A0','FMA264844','attachmentOf','dataset'),
 ('FMA258847','FMA45960','partOf','dataset'),('FMA258847','FMA45957','partOf','dataset'),('FMA258847','FMA22558','partOf','dataset'),
 ('FMA264844','FMA45961','partOf','dataset'),('FMA264844','FMA45958','partOf','dataset'),('FMA264844','FMA22559','partOf','dataset');
-- Il flessore lungo delle dita non si inserisce sull'alluce: l'impronta sulla
-- falange distale del 1º dito è del flessore lungo dell'alluce (Gray's).
UPDATE relations SET dst='FMA65014' WHERE kind='attachmentOf' AND src='ZA9793A2';
UPDATE relations SET dst='FMA65015' WHERE kind='attachmentOf' AND src='ZA3ECE1D';
UPDATE structures SET name_en='right flexor hallucis longus on 1st distal phalanx', description=COALESCE(description,'') || ' In Z-Anatomy l''oggetto è nominato «flexor digitorum longus on 1st distal phalanx», ma sta sulla falange distale dell''alluce: è l''inserzione del flessore lungo dell''alluce.' WHERE concept_id='ZA9793A2';
UPDATE structures SET name_en='left flexor hallucis longus on 1st distal phalanx', description=COALESCE(description,'') || ' In Z-Anatomy l''oggetto è nominato «flexor digitorum longus on 1st distal phalanx», ma sta sulla falange distale dell''alluce: è l''inserzione del flessore lungo dell''alluce.' WHERE concept_id='ZA3ECE1D';
UPDATE concepts SET name_en=(SELECT name_en FROM structures WHERE concept_id=concepts.concept_id) WHERE concept_id IN ('ZA9793A2','ZA3ECE1D');
COMMIT;
BEGIN;
-- Il flessore profondo delle dita non si inserisce sul pollice: l'impronta
-- sulla falange distale del pollice è del flessore lungo del pollice (Gray's);
-- la mesh del flessore lungo del pollice la tocca (0,1 mm).
UPDATE relations SET dst='FMA38482' WHERE kind='attachmentOf' AND src='ZABFB2BA';
UPDATE relations SET dst='FMA38484' WHERE kind='attachmentOf' AND src='ZA0460C9';
UPDATE structures SET name_en='right flexor pollicis longus on distal phalanx of thumb', description=COALESCE(description,'') || ' In Z-Anatomy l''oggetto è nominato «flexor digitorum profundus on distal phalanx of 1st finger», ma sta sulla falange distale del pollice: è l''inserzione del flessore lungo del pollice.' WHERE concept_id='ZABFB2BA';
UPDATE structures SET name_en='left flexor pollicis longus on distal phalanx of thumb', description=COALESCE(description,'') || ' In Z-Anatomy l''oggetto è nominato «flexor digitorum profundus on distal phalanx of 1st finger», ma sta sulla falange distale del pollice: è l''inserzione del flessore lungo del pollice.' WHERE concept_id='ZA0460C9';
UPDATE concepts SET name_en=(SELECT name_en FROM structures WHERE concept_id=concepts.concept_id) WHERE concept_id IN ('ZABFB2BA','ZA0460C9');
COMMIT;

-- Provenienza dei nomi inglesi cambiati qui sopra, e niente fonti fra i
-- sinonimi delle strutture ricostruite (le loro descrizioni le citano già).
BEGIN;
UPDATE structures SET synonyms = NULL WHERE content_source = 'reconstructed';
CREATE TABLE IF NOT EXISTS field_sources(concept_id TEXT NOT NULL, field TEXT NOT NULL, source TEXT NOT NULL, note TEXT, PRIMARY KEY(concept_id, field));
INSERT OR REPLACE INTO field_sources VALUES
 ('FMA37388','name_en','derived','in BodyParts3D questa mesh porta l''etichetta del lato opposto; nome e lato corretti sulla posizione'),
 ('FMA37389','name_en','derived','in BodyParts3D questa mesh porta l''etichetta del lato opposto; nome e lato corretti sulla posizione'),
 ('ZA9793A2','name_en','derived','in Z-Anatomy «flexor digitorum longus on 1st distal phalanx»; sta sull''alluce'),
 ('ZA3ECE1D','name_en','derived','in Z-Anatomy «flexor digitorum longus on 1st distal phalanx»; sta sull''alluce'),
 ('ZABFB2BA','name_en','derived','in Z-Anatomy «flexor digitorum profundus on distal phalanx of 1st finger»; sta sul pollice'),
 ('ZA0460C9','name_en','derived','in Z-Anatomy «flexor digitorum profundus on distal phalanx of 1st finger»; sta sul pollice');
COMMIT;
