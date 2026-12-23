"""Crée l'avatar animable d'une photo (le ZIP de la page de lecture), sans aucune vidéo.

Reprend les étapes d'export de app_lam.py (dépôt aigc3d/LAM, Apache-2.0). La page de LAM fait en
plus jouer à l'avatar les mouvements d'une vidéo d'exemple, ce qui ne sert qu'à sa vidéo de
démonstration : l'avatar exporté vient de la photo seule. Ici le modèle ne reçoit que la pose de
la photo elle-même.

À lancer depuis vendor/LAM avec son Python (voir scripts/creer_avatar.sh) :
    python make_avatar.py <photo> <avatar.zip> <blender>
"""
import ctypes
import os
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

PARTS = ("offset.ply", "skin.glb", "animation.glb", "vertex_order.json")  # ce que lit la page
TRACKING = "./model_zoo/flame_tracking_models"
LIBXML2 = Path(__file__).resolve().parent.parent / "vendor/libxml2/lib/libxml2.so.2"


def fail(message):
    sys.exit(f"ERREUR : {message}")


def write_zip(folder: Path, target: Path):
    """ZIP d'un dossier avec son entrée de dossier : la page en a besoin pour trouver les fichiers."""
    target.parent.mkdir(parents=True, exist_ok=True)
    partial = target.with_suffix(".partiel")
    with zipfile.ZipFile(partial, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.write(folder, folder.name + "/")
        for name in PARTS:
            archive.write(folder / name, f"{folder.name}/{name}")
    os.replace(partial, target)  # pas de ZIP à moitié écrit, qui serait réutilisé ensuite


def main(photo: Path, target: Path, blender: Path):
    lam_dir = Path.cwd()
    template = lam_dir / "assets/sample_oac/template_file.fbx"
    animation = lam_dir / "assets/sample_oac/animation.glb"
    for needed in (photo, blender, template, animation):
        if not needed.is_file():
            fail(f"fichier introuvable : {needed}")

    # Comme app_lam.launch_gradio_app. Les analyseurs d'arguments de LAM liraient les nôtres.
    os.environ.update({
        "APP_ENABLED": "1",
        "APP_MODEL_NAME": "./model_zoo/lam_models/releases/lam/lam-20k/step_045500/",
        "APP_INFER": "./configs/inference/lam-20k-8gpu.yaml",
        "APP_TYPE": "infer.lam",
        "NUMBA_THREADING_LAYER": "omp",
    })
    sys.argv = sys.argv[:1]
    sys.path.insert(0, str(lam_dir))

    import torch
    from PIL import Image, ImageOps

    if LIBXML2.is_file():  # posée par ensure_fbx (scripts/lib.sh) : le FBX SDK la veut déjà chargée
        ctypes.CDLL(str(LIBXML2), mode=ctypes.RTLD_GLOBAL)

    from app_lam import _build_model, parse_configs
    from lam.runners.infer.head_utils import prepare_motion_seqs, preprocess_image
    from tools.flame_tracking_single_image import FlameTrackingSingleImage
    from tools.generateARKITGLBWithBlender import generate_glb  # échoue ici si le FBX SDK manque

    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        source = work / "photo.png"
        try:
            with Image.open(photo) as image:
                ImageOps.exif_transpose(image).convert("RGB").save(source)  # photo de téléphone tournée
        except OSError as error:
            fail(f"photo illisible (JPG, PNG ou WebP attendu) : {error}")

        cfg, _ = parse_configs()
        model = _build_model(cfg)
        model.to("cuda")
        model.eval()
        tracking = FlameTrackingSingleImage(
            output_dir=str(work / "tracking"),
            alignment_model_path=f"{TRACKING}/68_keypoints_model.pkl",
            vgghead_model_path=f"{TRACKING}/vgghead/vgg_heads_l.trcd",
            human_matting_path=f"{TRACKING}/matting/stylematte_synth.pt",
            facebox_model_path=f"{TRACKING}/FaceBoxesV2.pth",
            detect_iris_landmarks=False,
        )

        if tracking.preprocess(str(source)) != 0:
            fail("aucun visage trouvé : prenez une photo de face, nette et bien éclairée")
        if tracking.optimize() != 0:
            fail("la mesure du visage a échoué (voir les messages ci-dessus)")
        code, tracked = tracking.export()
        if code != 0:
            fail("l'export de la mesure du visage a échoué (voir les messages ci-dessus)")
        tracked = Path(tracked)

        image, _, _, shape = preprocess_image(
            str(tracked / "images/00000_00.png"), mask_path=str(tracked / "fg_masks/00000_00.png"),
            intr=None, pad_ratio=0, bg_color=1.0, max_tgt_size=None, aspect_standard=1.0,
            enlarge_ratio=[1.0, 1.0], render_tgt_size=cfg.source_size, multiply=14, need_mask=True,
            get_shape_param=True)
        # Une seule pose : celle mesurée sur la photo (là où app_lam met les images d'une vidéo).
        pose = prepare_motion_seqs(
            str(tracked / "flame_param"), None, save_root=str(work), fps=30, bg_color=1.0,
            aspect_standard=1.0, enlarge_ratio=[1.0, 1.0], render_image_res=cfg.render_size,
            multiply=16, need_mask=False, shape_param=shape)
        pose["flame_params"]["betas"] = shape.unsqueeze(0)
        with torch.no_grad():
            result = model.infer_single_view(
                image.unsqueeze(0).to("cuda", torch.float32), None, None,
                render_c2ws=pose["render_c2ws"].to("cuda"),
                render_intrs=pose["render_intrs"].to("cuda"),
                render_bg_colors=pose["render_bg_colors"].to("cuda"),
                flame_params={key: value.to("cuda") for key, value in pose["flame_params"].items()})

        folder = work / target.stem
        folder.mkdir()
        mesh = Path(model.renderer.flame_model.save_shaped_mesh(shape.unsqueeze(0).to("cuda"), fd=str(folder)))
        result["cano_gs_lst"][0].save_ply(str(folder / "offset.ply"), rgb2sh=False, offset2xyz=True)
        generate_glb(input_mesh=mesh, template_fbx=template, output_glb=folder / "skin.glb",
                     blender_exec=blender)
        shutil.copy(animation, folder / "animation.glb")
        missing = [name for name in PARTS if not (folder / name).is_file()]
        if missing:
            fail(f"l'export n'a pas produit : {', '.join(missing)}")
        write_zip(folder, target)
    print(f"Avatar créé : {target}")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        fail("usage : python make_avatar.py <photo> <avatar.zip> <blender>")
    main(*(Path(argument).resolve() for argument in sys.argv[1:]))
