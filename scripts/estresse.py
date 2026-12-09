# Stress test: the same random operations (create, write in the middle, append, truncate, rename, delete) on a
# reference folder and on the NTFS volume, checking the touched file after EVERY operation. Stops at the 1st difference.
#   python3 -I scripts/estresse.py <empty_reference_folder> <ntfs_volume> <number_of_operations>
# It found the 17/10/2026 corruption (docs/correcoes/2026-10-17_dados-errados-ao-reaproveitar-registro.md).
import os, random, sys
ref, alvo, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
random.seed(17102026); nomes = []; hist = {}
def confere(i, desc, nome):
    hist.setdefault(nome.split("_")[1], []).append(f"op {i}: {desc} -> ref={os.path.getsize(os.path.join(ref,nome)) if os.path.exists(os.path.join(ref,nome)) else None}")
    a = os.path.join(ref, nome); b = os.path.join(alvo, nome)
    if os.path.exists(a) != os.path.exists(b) or (os.path.exists(a) and open(a,"rb").read() != open(b,"rb").read()):
        ta = os.path.getsize(a) if os.path.exists(a) else None; tb = os.path.getsize(b) if os.path.exists(b) else None
        print(f"DIVERGED at operation {i}: {desc} on {nome!r} | ref={ta} vol={tb}")
        for linha in hist.get(nome.split("_")[1], [])[-8:]: print("   history:", linha)
        sys.exit(1)
for i in range(n):
    op = random.random()
    if op < 0.45 or not nomes:
        nome = f"arq_{i}_çã é.bin"; dados = os.urandom(random.choice([1, 7, 511, 513, 1023, 4097, 65537, random.randint(1, 3_000_000)]))
        for b in (ref, alvo): open(os.path.join(b, nome), "wb").write(dados)
        nomes.append(nome); confere(i, f"create {len(dados)} B", nome)
    elif op < 0.70:
        nome = random.choice(nomes); tam = os.path.getsize(os.path.join(ref, nome)); pos = random.randint(0, tam); dados = os.urandom(random.randint(1, 70000))
        for b in (ref, alvo):
            with open(os.path.join(b, nome), "r+b") as f: f.seek(pos); f.write(dados)
        confere(i, f"write {len(dados)} B at position {pos} (size {tam})", nome)
    elif op < 0.80:
        nome = random.choice(nomes); dados = os.urandom(random.randint(1, 9000))
        for b in (ref, alvo): open(os.path.join(b, nome), "ab").write(dados)
        confere(i, f"append {len(dados)} B", nome)
    elif op < 0.88:
        nome = random.choice(nomes); tam = os.path.getsize(os.path.join(ref, nome)); novo = random.randint(0, tam)
        for b in (ref, alvo): os.truncate(os.path.join(b, nome), novo)
        confere(i, f"truncate from {tam} to {novo}", nome)
    elif op < 0.94:
        nome = random.choice(nomes); novo = nome.replace("arq_", "ren_", 1) + f"_{i}"
        for b in (ref, alvo): os.rename(os.path.join(b, nome), os.path.join(b, novo))
        nomes[nomes.index(nome)] = novo; confere(i, "rename", novo)
    else:
        nome = random.choice(nomes)
        for b in (ref, alvo): os.remove(os.path.join(b, nome))
        nomes.remove(nome); confere(i, "delete", nome)
print("no divergence in", n, "operations")
