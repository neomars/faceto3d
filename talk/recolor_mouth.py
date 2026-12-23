"""Teinte l'intérieur de la bouche d'un avatar LAM (ZIP) en couleur de langue.

LAM reconstruit le visage à partir d'une photo bouche fermée : il ne sait rien de l'intérieur
de la bouche et le remplit de points pâles, qui paraissent blancs quand l'avatar parle.

Usage : python3 recolor_mouth.py <avatar.zip> <dossier de sortie>
Écrit sur la sortie standard le chemin du ZIP à utiliser : une copie teintée, ou l'original
si son contenu n'est pas celui attendu. L'original n'est jamais modifié.
"""
import hashlib
import io
import json
import struct
import sys
import zipfile
from pathlib import Path

# Sommets du maillage FLAME au bord intérieur des lèvres
# (lam/models/rendering/flame_model/flame.py du dépôt aigc3d/LAM, Apache-2.0).
LIP_RING = (
    1595, 1746, 1747, 1742, 1739, 1665, 1666, 3514, 2783, 2782, 2854, 2857, 2862, 2861, 2731,
    1572, 1573, 1860, 1862, 1830, 1835, 1852, 3497, 2941, 2933, 2930, 2945, 2943, 2709, 2708,
    1594, 2730,
)
VERTICES = 20018  # maillage des exports LAM : FLAME subdivisé, sans dents
TONGUE = (0.70, 0.34, 0.38)  # bas de la bouche
PALATE = (0.22, 0.12, 0.12)  # fond de la bouche, vers le haut


def read_positions(glb: bytes):
    """Positions des sommets du maillage contenu dans un fichier GLB."""
    chunks, offset = {}, 12
    while offset < len(glb):
        length, kind = struct.unpack_from("<I4s", glb, offset)
        chunks[kind] = glb[offset + 8:offset + 8 + length]
        offset += 8 + length
    doc = json.loads(chunks[b"JSON"])
    accessor = doc["accessors"][doc["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]
    if accessor["componentType"] != 5126 or accessor["type"] != "VEC3":
        raise ValueError("format de maillage inattendu")
    view = doc["bufferViews"][accessor["bufferView"]]
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    stride = view.get("byteStride") or 12
    return [struct.unpack_from("<3f", chunks[b"BIN\0"], start + i * stride)
            for i in range(accessor["count"])]


def recolor(ply: bytes, vertices) -> bytes:
    """Recolore les points situés dans la bouche, derrière les lèvres."""
    start = ply.index(b"end_header\n") + len(b"end_header\n")
    header = ply[:start].decode("ascii").splitlines()
    props = [line.split() for line in header if line.startswith("property ")]
    count = next(int(line.split()[-1]) for line in header if line.startswith("element vertex "))
    if "format binary_little_endian 1.0" not in header or any(p[1] != "float" for p in props):
        raise ValueError("format de points inattendu")
    if count != VERTICES or len(vertices) != VERTICES:
        raise ValueError(f"{count} points au lieu de {VERTICES}")
    names = [p[-1] for p in props]
    size = 4 * len(names)
    xyz, color = 4 * names.index("x"), 4 * names.index("f_dc_0")

    # Chaque point = un sommet du maillage + un décalage.
    points = []
    for i, vertex in enumerate(vertices):
        offset = struct.unpack_from("<3f", ply, start + i * size + xyz)
        points.append(tuple(v + o for v, o in zip(vertex, offset)))

    lips = [vertices[i] for i in LIP_RING]
    center = sum(v[0] for v in lips) / len(lips)
    half = (max(v[0] for v in lips) - min(v[0] for v in lips)) / 2
    bottom, top = min(v[1] for v in lips), max(v[1] for v in lips)
    front = max(v[2] for v in lips)

    # Les points du haut et des côtés gardent leur couleur : cachés par la peau, ils ne se
    # voient pas dans la bouche mais transparaissent sous le nez et aux coins des lèvres.
    mouth = [i for i, (x, y, z) in enumerate(points)
             if abs(x - center) < 0.8 * half and bottom - 0.02 < y < bottom + 0.006
             and front - 0.09 < z < front - 0.042]
    if not 5 <= len(mouth) <= 200:  # 14 à 18 sur les avatars d'exemple
        raise ValueError(f"bouche introuvable ({len(mouth)} points)")

    out = bytearray(ply)
    for i in mouth:
        up = min(1.0, max(0.0, (points[i][1] - (bottom - 0.008)) / (top - bottom - 0.004)))
        rgb = [low * (1 - up) + high * up for low, high in zip(TONGUE, PALATE)]
        struct.pack_into("<3f", out, start + i * size + color, *rgb)
    return bytes(out)


def tinted_zip(source: Path) -> bytes:
    with zipfile.ZipFile(source) as zin:
        names = zin.namelist()
        ply = next(n for n in names if n.endswith("/offset.ply"))
        glb = next(n for n in names if n.endswith("/skin.glb"))
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as zout:
            # Toutes les entrées, dossiers compris : l'interface lit le nom du dossier.
            for info in zin.infolist():
                data = zin.read(info)
                if info.filename == ply:
                    data = recolor(data, read_positions(zin.read(glb)))
                zout.writestr(info, data)
    return buffer.getvalue()


def main(source: str, out_dir: str) -> None:
    try:
        data = tinted_zip(Path(source))
        # L'empreinte dans le nom évite que le navigateur garde une ancienne copie.
        name = f"{Path(source).stem}-{hashlib.sha1(data).hexdigest()[:8]}.zip"
        target = Path(out_dir).resolve() / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        print(target)
    except Exception as error:  # la teinte est un plus : ne jamais bloquer le lancement
        print(f"AVERTISSEMENT : bouche non teintée ({error!r}).", file=sys.stderr)
        print(source)


if __name__ == "__main__":
    main(*sys.argv[1:3])
