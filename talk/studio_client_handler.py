"""Page de lecture : choisir le visage (y compris en envoyant une photo) et la voix.

Prolonge le module LamClient d'OpenAvatarChat. La page charge toujours l'avatar à la même adresse :
on y sert le ZIP choisi. Rien d'autre ne dépend du visage, l'animation ne venant que du son.
"""
import asyncio
import io
import os
import re
import subprocess
import sys
import threading
import time
import unicodedata
from pathlib import Path

import edge_tts
from fastapi import Request
from fastapi.responses import FileResponse, JSONResponse
from loguru import logger
from PIL import Image
from pydantic import Field

from chat_engine.common.handler_base import HandlerBaseInfo
# Le module et non la classe : OpenAvatarChat prend la première classe « handler » visible ici.
from client.ws_lam_client import ws_lam_client_handler as lam

PAYS = {"fr-FR": "France", "fr-BE": "Belgique", "fr-CA": "Canada", "fr-CH": "Suisse"}
EXTENSIONS = {"JPEG": ".jpg", "PNG": ".png", "WEBP": ".webp"}
TAILLE_MAX = 25 * 1024 * 1024


class Studio:
    """Le visage et la voix choisis, gardés dans vendor/avatars pour le prochain lancement."""

    def __init__(self, root: Path, served: Path, source: Path, default_voice: str):
        self.root = root
        self.folder = root / "vendor/avatars"
        self.folder.mkdir(parents=True, exist_ok=True)
        self.served = served          # ZIP envoyé à la page : une copie à la bouche teintée
        self.served_folder = served.parent
        self.source = source          # ZIP d'origine du visage affiché
        self.default_voice = default_voice
        self.voices = []
        self.job = {"etat": "aucune", "message": ""}
        self.job_start = 0.0
        self.lock = threading.Lock()

    # ------------------------------------------------------------------ visages
    def faces(self) -> dict:
        """identifiant -> (nom affiché, ZIP)"""
        faces = {}
        example = Path(lam.__file__).parent / "lam_samples/barbara.zip"
        if example.is_file():
            faces["exemple"] = ("Exemple", example)
        for path in sorted(self.folder.glob("*.zip"), key=lambda p: p.stat().st_mtime, reverse=True):
            name = " ".join(re.sub(r"-[0-9a-f]{8}$", "", path.stem).replace("_", " ").split())
            faces[path.name] = (name or path.stem, path)
        if not self.current(faces):   # ZIP donné au lancement et rangé ailleurs
            faces["lancement"] = (self.source.stem, self.source)
        return faces

    def current(self, faces: dict) -> str:
        return next((key for key, (_, path) in faces.items() if path.resolve() == self.source.resolve()), "")

    def choose(self, source: Path):
        result = subprocess.run(
            [sys.executable, str(self.root / "talk/recolor_mouth.py"), str(source), str(self.served_folder)],
            capture_output=True, text=True, check=True)
        if result.stderr:
            logger.warning(result.stderr.strip())
        self.served = Path(result.stdout.splitlines()[-1])
        self.source = source
        (self.folder / "courant.txt").write_text(f"{source}\n", encoding="utf-8")

    def lam_installed(self) -> bool:
        ok = self.root / "vendor/LAM/.setup_ok"
        return (ok.is_file() and "export=1" in ok.read_text()
                and (self.root / "vendor/blender-4.0.2-linux-x64/blender").is_file())

    def create(self, photo: Path):
        """Crée le visage d'une photo (dans un fil à part : cela dure quelques minutes)."""
        # Le script active le Python de LAM : celui du serveur ne doit pas s'en mêler.
        env = {k: v for k, v in os.environ.items() if k not in ("VIRTUAL_ENV", "PYTHONHOME", "PYTHONPATH")}
        try:
            process = subprocess.Popen(
                ["bash", str(self.root / "scripts/creer_avatar.sh"), str(photo)], env=env,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, errors="replace")
            error = last = ""
            for line in process.stderr:
                sys.stderr.write(line)   # la progression reste visible dans le terminal
                last = line.strip() or last
                if line.startswith("ERREUR : "):
                    error = line.removeprefix("ERREUR : ").strip()
                elif "out of memory" in line:
                    error = ("Mémoire du GPU insuffisante. Arrêtez le serveur puis lancez : "
                             "bash scripts/lancer.sh votre_photo.jpg")
            output = process.stdout.read().splitlines()
            if process.wait() != 0 or not output:
                raise RuntimeError(error or f"La création a échoué (détails dans le terminal) : {last[:200]}")
            self.choose(Path(output[-1]))
            self.job = {"etat": "finie", "message": ""}
        except Exception as e:
            logger.error(f"Création du visage : {e}")
            self.job = {"etat": "erreur", "message": str(e)}
        finally:
            photo.unlink(missing_ok=True)

    # ------------------------------------------------------------------ voix
    def voice(self) -> str:
        chosen = self.folder / "voix.txt"
        return (chosen.read_text(encoding="utf-8").strip() if chosen.is_file() else "") or self.default_voice

    async def list_voices(self) -> list:
        if not self.voices:
            try:
                found = [v for v in await edge_tts.list_voices() if v["Locale"].startswith("fr-")]
                found.sort(key=lambda v: (v["Locale"] != "fr-FR", v["Locale"], v["ShortName"]))
                for v in found:
                    name = v["ShortName"].split("-")[-1].replace("Neural", "").replace("Multilingual", "")
                    gender = "femme" if v["Gender"] == "Female" else "homme"
                    self.voices.append({"id": v["ShortName"],
                                        "nom": f"{name} ({gender}, {PAYS.get(v['Locale'], v['Locale'])})"})
            except Exception as e:
                logger.warning(f"Liste des voix indisponible : {e}")
        return self.voices or [{"id": self.voice(), "nom": self.voice()}]

    # ------------------------------------------------------------------ routes
    def register(self, app, asset_route: str):
        def refuse(message: str, status: int = 400):
            return JSONResponse(status_code=status, content={"message": message})

        def foreign(request: Request) -> bool:
            # Un autre site ouvert dans le navigateur ne peut pas ajouter cet en-tête.
            return "x-faceto3d" not in request.headers

        async def chosen_id(request: Request) -> str:
            try:
                return str((await request.json())["id"])
            except (ValueError, KeyError, TypeError):
                return ""

        @app.get(asset_route + "/{file_name}")
        async def chosen_face(file_name: str):
            return FileResponse(self.served, headers={"Cache-Control": "no-store"})

        @app.get("/faceto3d/etat")
        async def state():
            faces = self.faces()
            job = dict(self.job)
            if job["etat"] == "en cours":
                job["secondes"] = int(time.monotonic() - self.job_start)
            return {"visages": [{"id": key, "nom": name} for key, (name, _) in faces.items()],
                    "visage": self.current(faces), "voix": await self.list_voices(),
                    "voixChoisie": self.voice(), "creation": job}

        @app.post("/faceto3d/visage")
        async def face(request: Request):
            if foreign(request):
                return refuse("requête refusée", 403)
            faces = self.faces()
            key = await chosen_id(request)
            if key not in faces:
                return refuse("Visage inconnu.", 404)
            await asyncio.to_thread(self.choose, faces[key][1])
            return {}

        @app.post("/faceto3d/voix")
        async def voice(request: Request):
            if foreign(request):
                return refuse("requête refusée", 403)
            name = await chosen_id(request)
            if not re.fullmatch(r"fr-[A-Z]{2}-[A-Za-z]+Neural", name):
                return refuse("Voix inconnue.")
            (self.folder / "voix.txt").write_text(f"{name}\n", encoding="utf-8")
            return {}

        @app.post("/faceto3d/photo")
        async def photo(request: Request, nom: str = "photo"):
            if foreign(request):
                return refuse("requête refusée", 403)
            too_big = "Photo trop lourde (25 Mo au plus)."
            if int(request.headers.get("content-length") or 0) > TAILLE_MAX:
                return refuse(too_big, 413)
            data = await request.body()
            if len(data) > TAILLE_MAX:
                return refuse(too_big, 413)
            try:
                with Image.open(io.BytesIO(data)) as image:
                    extension = EXTENSIONS[image.format]
                    image.verify()
            except Exception:
                return refuse("Photo illisible : envoyez un fichier JPG, PNG ou WebP (pas HEIC).", 415)
            if not self.lam_installed():
                return refuse("LAM n'est pas installé : arrêtez le serveur et lancez bash scripts/lancer.sh", 409)
            with self.lock:
                if self.job["etat"] == "en cours":
                    return refuse("Une création est déjà en cours.", 409)
                self.job = {"etat": "en cours", "message": ""}
                self.job_start = time.monotonic()
            # Le nom du fichier devient celui du visage dans la liste.
            stem = unicodedata.normalize("NFKD", Path(nom).stem.replace("’", " ")).encode("ascii", "ignore").decode()
            stem = re.sub(r"[^A-Za-z0-9-]+", "_", stem).strip("_-")[:40] or "photo"
            path = self.root / "vendor/photos" / f"{stem}{extension}"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
            threading.Thread(target=self.create, args=(path,), daemon=True).start()
            return JSONResponse(status_code=202, content={})


class StudioConfig(lam.WsLamClientConfigModel):
    faceto3d_root: str = Field(description="dossier du dépôt faceto3d")
    source_avatar: str = Field(description="ZIP du visage choisi au lancement, avant teinte de la bouche")
    voice: str = Field(default="fr-FR-DeniseNeural")


class Faceto3dClientHandler(lam.WsLamClientHandler):
    def get_handler_info(self) -> HandlerBaseInfo:
        return HandlerBaseInfo(config_model=StudioConfig,
                               client_session_delegate_class=lam.WsLamClientSessionDelegate)

    def on_setup_app(self, app, ui, parent_block=None):
        config = self.handler_config
        studio = Studio(Path(config.faceto3d_root), Path(self.asset_dir) / self.asset_name,
                        Path(config.source_avatar), config.voice)
        # Avant les routes du parent : la première déclarée répond, et l'adresse de l'avatar est à nous.
        studio.register(app, self.asset_route)
        super().on_setup_app(app, ui, parent_block)
