"""Ajoute ou retire la zone de texte dans l'interface web d'OpenAvatarChat (déjà compilée).

Usage : python3 patch_webui.py <dossier dist> <lecture|fr>
Relancé à chaque démarrage : seul le mode lecture garde la zone de texte.
"""
import hashlib
import re
import sys
from pathlib import Path


def main(dist: str, mode: str) -> None:
    index = Path(dist) / "index.html"
    html = index.read_text(encoding="utf-8")
    html = re.sub(r'\n\s*<script src="\./reader_panel\.js[^>]*></script>', "", html)
    if mode == "lecture":
        if "<head>" not in html:
            sys.exit(f"Page inattendue : {index}")
        script = (Path(__file__).resolve().parent / "reader_panel.js").read_bytes()
        (index.parent / "reader_panel.js").write_bytes(script)
        # En tête de page, pour passer avant l'interface. L'empreinte évite une copie en cache.
        version = hashlib.sha1(script).hexdigest()[:8]
        html = html.replace("<head>", f'<head>\n    <script src="./reader_panel.js?v={version}"></script>', 1)
    index.write_text(html, encoding="utf-8")


if __name__ == "__main__":
    main(*sys.argv[1:3])
