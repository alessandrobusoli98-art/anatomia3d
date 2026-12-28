# (chiave, [sorgenti Z, None = scegli per lato dal baricentro], nome EN con {s}, nome IT con {s}, latino, sistema, regione, coppia)
# {s} = right/left in inglese, destro/sinistro in italiano. Pari: un oggetto per lato.
HEAD, NECK, THORAX, ABDOMEN, PELVIS, BACK, ULIMB, LLIMB = 1, 2, 3, 4, 5, 6, 7, 8
PAIRED = [
 # masticatori
 ("Temporalis muscle", "{s} temporalis", "muscolo temporale {s}", "Musculus temporalis", HEAD),
 ("Superficial part of masseter", "superficial part of {s} masseter", "parte superficiale del muscolo massetere {s}", "Pars superficialis musculi masseteris", HEAD),
 ("Deep part of masseter", "deep part of {s} masseter", "parte profonda del muscolo massetere {s}", "Pars profunda musculi masseteris", HEAD),
 ("Medial pterygoid muscle", "{s} medial pterygoid", "muscolo pterigoideo mediale {s}", "Musculus pterygoideus medialis", HEAD),
 ("Superior head of lateral pterygoid muscle", "superior head of {s} lateral pterygoid", "capo superiore del muscolo pterigoideo laterale {s}", "Caput superius musculi pterygoidei lateralis", HEAD),
 ("Inferior head of lateral pterygoid muscle", "inferior head of {s} lateral pterygoid", "capo inferiore del muscolo pterigoideo laterale {s}", "Caput inferius musculi pterygoidei lateralis", HEAD),
 # mimici
 ("Frontalis", "frontal belly of {s} occipitofrontalis", "ventre frontale del muscolo occipitofrontale {s}", "Venter frontalis musculi occipitofrontalis", HEAD),
 ("Occipitalis", "occipital belly of {s} occipitofrontalis", "ventre occipitale del muscolo occipitofrontale {s}", "Venter occipitalis musculi occipitofrontalis", HEAD),
 ("Temporoparietalis muscle", "{s} temporoparietalis", "muscolo temporoparietale {s}", "Musculus temporoparietalis", HEAD),
 ("Procerus", "{s} procerus", "muscolo procero {s}", "Musculus procerus", HEAD),
 ("Corrugator supercilii", "{s} corrugator supercilii", "muscolo corrugatore del sopracciglio {s}", "Musculus corrugator supercilii", HEAD),
 ("Orbital part of orbicularis oculi", "orbital part of {s} orbicularis oculi", "porzione orbitaria del muscolo orbicolare dell'occhio {s}", "Pars orbitalis musculi orbicularis oculi", HEAD),
 ("Palpebral part of orbicularis oculi", "palpebral part of {s} orbicularis oculi", "porzione palpebrale del muscolo orbicolare dell'occhio {s}", "Pars palpebralis musculi orbicularis oculi", HEAD),
 ("Nasalis muscle", "{s} nasalis", "muscolo nasale {s}", "Musculus nasalis", HEAD),
 ("Depressor septi nasi", "{s} depressor septi nasi", "muscolo depressore del setto nasale {s}", "Musculus depressor septi nasi", HEAD),
 ("Levator nasolabialis", "{s} levator labii superioris alaeque nasi", "muscolo elevatore del labbro superiore e dell'ala del naso {s}", "Musculus levator labii superioris alaeque nasi", HEAD),
 ("Levator labii superioris", "{s} levator labii superioris", "muscolo elevatore del labbro superiore {s}", "Musculus levator labii superioris", HEAD),
 ("Zygomaticus major muscle", "{s} zygomaticus major", "muscolo zigomatico maggiore {s}", "Musculus zygomaticus major", HEAD),
 ("Zygomaticus minor muscle", "{s} zygomaticus minor", "muscolo zigomatico minore {s}", "Musculus zygomaticus minor", HEAD),
 ("Levator anguli oris", "{s} levator anguli oris", "muscolo elevatore dell'angolo della bocca {s}", "Musculus levator anguli oris", HEAD),
 ("Risorius", "{s} risorius", "muscolo risorio {s}", "Musculus risorius", HEAD),
 ("Bucinator", "{s} buccinator", "muscolo buccinatore {s}", "Musculus buccinator", HEAD),
 ("Depressor anguli oris", "{s} depressor anguli oris", "muscolo depressore dell'angolo della bocca {s}", "Musculus depressor anguli oris", HEAD),
 # In Z-Anatomy si chiama «depressor labii superioris», ma sta sotto il labbro inferiore.
 ("Depressor labii superioris", "{s} depressor labii inferioris", "muscolo depressore del labbro inferiore {s}", "Musculus depressor labii inferioris", HEAD),
 ("Mentalis muscle", "{s} mentalis", "muscolo mentale {s}", "Musculus mentalis", HEAD),
 # tronco
 ("Latissimus dorsi", "{s} latissimus dorsi", "muscolo gran dorsale {s}", "Musculus latissimus dorsi", BACK),
 ("Rectus abdominis muscle", "{s} rectus abdominis", "muscolo retto dell'addome {s}", "Musculus rectus abdominis", ABDOMEN),
 ("Internal abdominal oblique", "{s} internal oblique", "muscolo obliquo interno dell'addome {s}", "Musculus obliquus internus abdominis", ABDOMEN),
 ("Transversus abdominis muscle", "{s} transversus abdominis", "muscolo trasverso dell'addome {s}", "Musculus transversus abdominis", ABDOMEN),
 ("Pyramidalis muscle", "{s} pyramidalis", "muscolo piramidale dell'addome {s}", "Musculus pyramidalis", ABDOMEN),
 ("Quadratus lumborum muscle", "{s} quadratus lumborum", "muscolo quadrato dei lombi {s}", "Musculus quadratus lumborum", ABDOMEN),
 ("Multifidus colli muscle", "{s} multifidus cervicis", "muscolo multifido del collo {s}", "Musculus multifidus cervicis", BACK),
 ("Multifidus thoracis", "{s} multifidus thoracis", "muscolo multifido del torace {s}", "Musculus multifidus thoracis", BACK),
 ("Multifidus lumborum", "{s} multifidus lumborum", "muscolo multifido dei lombi {s}", "Musculus multifidus lumborum", BACK),
 ("Inguinal ligament", "{s} inguinal ligament", "legamento inguinale {s}", "Ligamentum inguinale", PELVIS),
 # piede
 ("Quadratus plantae muscle", "{s} quadratus plantae", "muscolo quadrato della pianta {s}", "Musculus quadratus plantae", LLIMB),
 ("Extensor digitorum brevis", "{s} extensor digitorum brevis", "muscolo estensore breve delle dita {s}", "Musculus extensor digitorum brevis", LLIMB),
 ("Dorsal interossei muscles of foot", "set of dorsal interossei of {s} foot", "muscoli interossei dorsali del piede {s}", "Musculi interossei dorsales pedis", LLIMB),
]
# Solo il lato destro: il sinistro c'è già, in tre parti.
ONLY_RIGHT = [("Longus colli muscle", "{s} longus colli", "muscolo lungo del collo {s}", "Musculus longus colli", NECK)]
UNPAIRED = [("Orbicularis oris", "orbicularis oris", "muscolo orbicolare della bocca", "Musculus orbicularis oris", HEAD)]
LIGAMENTS = {"Inguinal ligament"}
FACE = {k for k, *_ in PAIRED[6:25]} | {"Orbicularis oris"}
