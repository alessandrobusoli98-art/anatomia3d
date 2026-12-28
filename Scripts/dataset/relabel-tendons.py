import json,sqlite3,subprocess,sys,re,numpy as np
db=sqlite3.connect(sys.argv[1]); cache={}
def pts(c):
    if c not in cache: cache[c]=np.array(json.loads(subprocess.check_output([".build/release/a3dtool","dump-points",c])))
    return cache[c]
def mind(a,b):
    a=a[::max(1,len(a)//500)]; b=b[::max(1,len(b)//300)]; return float(np.sqrt(((a[:,None,:]-b[None,:,:])**2).sum(-1)).min())
tendons=db.execute("select concept_id,name_en,name_it from structures where concept_id like 'TD%' and mesh_index is not null").fetchall()
changed=0; far=[]
for tid,en,it in tendons:
    m=db.execute("select dst from relations where src=? and kind='partOf'",(tid,)).fetchone()
    if not m: continue
    feet=db.execute("select a.concept_id,a.name_en,a.description from relations r join structures a on a.concept_id=r.src where r.kind='attachmentOf' and r.dst=? and a.mesh_index is not null",(m[0],)).fetchall()
    if not feet: continue
    tp=pts(tid)
    d,fid,fname,fdesc=min(((mind(tp,pts(f)),f,n,desc) for f,n,desc in feet),key=lambda x:x[0])
    if d>12: far.append((tid,en,round(d,1),fname)); continue
    prox=(fdesc or "").startswith("Area di origine")
    new_en=re.sub(r"^(proximal|distal) tendon","%s tendon"%("proximal" if prox else "distal"),en)
    new_it=re.sub(r"^tendine (prossimale|distale)","tendine %s"%("prossimale" if prox else "distale"),it) if it else it
    if new_en!=en or new_it!=it:
        db.execute("update structures set name_en=?,name_it=? where concept_id=?",(new_en,new_it,tid))
        db.execute("update concepts set name_en=?,name_it=? where concept_id=?",(new_en,new_it,tid)); changed+=1
db.commit()
print("porzioni tendinee rietichettate per tipo di impronta (materiale Z-Anatomia):",changed,"su",len(tendons))
for u in far: print("   lontano dall'impronta:",u)
