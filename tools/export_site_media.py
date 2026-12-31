#!/usr/bin/env python3
"""Fabrique les médias 3D du site à partir des techniques kamae — ticket #42.

Une commande, reproductible depuis un clone propre (ADR-0002 du site : les médias ne vivent pas
dans le git du site) :

  1. build    délégué à tools/technique.sh (GODOT=..., --no-video ; SKIP_BUILD=1 avec --skip-build) ;
  2. export   tools/export_viewer.gd --characters (appelé par technique.sh) → viewer/ ;
  3. assemblage d'un arbre canonique : un <slug>.motion.json par technique (motion.bin en base64
     sous "data", phases portant leur "name" porté par l'export), libellé humain construit depuis
     les dimensions du référentiel (situation × attaque × technique, jamais legacyTitle), figures
     partagées mincies par tools/slim_glb.py.

Sorties :
  --out       arbre canonique : toutes les techniques construites (sert la review) ;
  --site-out  sous-ensemble approuvé : seuls les mouvements du référentiel dont
              mediaApprouvee est vrai (+ figures). Un brouillon non approuvé n'atteint jamais le site.

    Pillow (PIL) est requis pour mincer les figures : tools/kamae_env.py ajoute les répertoires
    connus (ex. /tmp/pylibs) si le python système ne l'a pas ; GODOT et XDG_DATA_HOME se résolvent
    de la même façon — voir `python3 tools/kamae_env.py doctor`.
    python3 tools/export_site_media.py --referentiel /path/site/data/referentiel.json \
        --out techniques/build/site-media --site-out /path/site/public/kamae/media \
        [--godot /path/Godot] [--skip-build] [--only slug[,slug...]]
"""
import argparse
import base64
import json
import os
import re
import subprocess
import sys

import kamae_env

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def slug_underscore(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")


def referentiel_index(path: str):
    """slug (tirets) → mouvement, et id d'entité → nom, pour libellés et approbation."""
    with open(path) as fh:
        data = json.load(fh)
    par_slug = {m["slug"]: m for m in data.get("mouvements", [])}
    noms = {}
    for cle in ("situations", "attaques", "techniques"):
        for ent in data.get(cle, []):
            noms[ent["id"]] = ent.get("nom", ent["id"])
    return par_slug, noms


def label_from_dimensions(mouvement, noms):
    """Le libellé humain se construit depuis les noms des trois dimensions (GLOSSARY « Mouvement »)."""
    ids = [mouvement.get("situationId"), mouvement.get("attaqueId"), mouvement.get("techniqueId")]
    return " · ".join(noms.get(i, i) for i in ids if i)


def slim_figure(glb: str, out_dir: str, stem: str):
    """Figure partagée : glb → gltf JSON + images allégées (slim_glb.py), une seule fois."""
    json_out = os.path.abspath(os.path.join(out_dir, stem + ".gltf.json"))
    if os.path.exists(json_out):
        return
    subprocess.run(
        [sys.executable, os.path.join(ROOT, "tools", "slim_glb.py"), "--gltf", os.path.abspath(glb), json_out,
         os.path.abspath(os.path.join(out_dir, stem))],
        check=True, cwd=ROOT)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--techniques", default=os.path.join(ROOT, "techniques"))
    ap.add_argument("--referentiel", help="data/referentiel.json du site (libellés, approbation)")
    ap.add_argument("--out", required=True, help="arbre canonique (toutes les techniques construites)")
    ap.add_argument("--site-out", help="sous-ensemble approuvé (mediaApprouvee) + figures, prêt à copier sur le site")
    ap.add_argument("--godot", default=os.environ.get("GODOT"))
    ap.add_argument("--skip-build", action="store_true", help="réutilise le dernier build (technique.sh SKIP_BUILD=1)")
    ap.add_argument("--only", help="liste de slugs (tirets ou underscores) à construire, sinon tout")
    ap.add_argument("--resume", action="store_true", help="saute les techniques déjà assemblées dans --out")
    args = ap.parse_args()
    args.godot = kamae_env.resolve_godot(args.godot)

    # Pré-vol : une erreur de syntaxe GDScript coûte 124 builds ratés silencieux ; on la voit ici en 5 s.
    for script in ("res://src/posing/TechniqueScript.gd", "res://src/rig/HandOrient.gd"):
        pre = subprocess.run([args.godot, "--headless", "--check-only", "-s", script],
                             cwd=ROOT, capture_output=True, text=True)
        if pre.returncode != 0:
            print(f"!! pré-vol échoué : {script}\n{pre.stdout.strip()[-400:]}", file=sys.stderr)
            sys.exit(2)

    os.makedirs(args.out, exist_ok=True)
    ref_par_slug, noms = referentiel_index(args.referentiel) if args.referentiel else ({}, {})

    fichiers = sorted(f for f in os.listdir(args.techniques) if f.endswith(".json"))
    if args.only:
        wanted = {o.replace("-", "_") for o in args.only.split(",")}
        def stem_match(fichier):
            stem = fichier[:-5]
            return stem.replace("-", "_") in wanted or slug_underscore(
                json.load(open(os.path.join(args.techniques, fichier))).get("name", stem)) in wanted
        fichiers = [f for f in fichiers if stem_match(f)]

    construite = 0

    echecs = 0
    for fichier in fichiers:
      try:
          print(f"== {fichier}", flush=True)
          chemin = os.path.join(args.techniques, fichier)
          if args.resume:
              _name = json.load(open(chemin)).get("name", fichier[:-5])
              _m = ref_par_slug.get(fichier[:-5]) or ref_par_slug.get(slug_underscore(_name))
              _slug = _m["slug"] if _m else slug_underscore(_name)
              if os.path.exists(os.path.join(args.out, _slug + ".motion.json")):
                  continue
          with open(chemin) as fh:
              name = json.load(fh).get("name", fichier[:-5])
          slug_u = slug_underscore(name)
          env = dict(os.environ, GODOT=args.godot)
          if args.skip_build:
              env["SKIP_BUILD"] = "1"
          build = subprocess.run(["bash", "tools/technique.sh", os.path.relpath(chemin, ROOT), "--no-video"],
                                 env=env, cwd=ROOT, capture_output=True, text=True)
          if build.returncode != 0 or "build failed" in build.stderr:
              echecs += 1
              print(f"!! build raté pour {fichier} : {build.stderr.strip().splitlines()[-1] if build.stderr else build.returncode}",
                    file=sys.stderr)
              continue
          viewer = os.path.join(ROOT, "techniques", "build", slug_u, "viewer")
          meta_src = os.path.join(viewer, slug_u + ".motion.json")
          bin_src = os.path.join(viewer, slug_u + ".motion.bin")
          if not (os.path.exists(meta_src) and os.path.exists(bin_src)):
              echecs += 1
              print(f"!! export viewer absent pour {fichier}", file=sys.stderr)
              continue
          with open(meta_src) as fh:
              meta = json.load(fh)
          with open(bin_src, "rb") as fh:
              meta["data"] = base64.b64encode(fh.read()).decode()

          # slug et libellé : le référentiel fait autorité (tirets), dimensions pour le libellé.
          mouvement = ref_par_slug.get(fichier[:-5]) or ref_par_slug.get(slug_u)
          slug = mouvement["slug"] if mouvement else slug_u
          if mouvement:
              meta["title"] = label_from_dimensions(mouvement, noms)

          with open(os.path.join(args.out, slug + ".motion.json"), "w") as fh:
              json.dump(meta, fh, ensure_ascii=False)
          construite += 1

          # figures partagées : une fois, depuis le premier export qui les fournit.
          for stem in ("tori", "uke1"):
              glb = os.path.join(viewer, stem + ".glb")
              if os.path.exists(glb):
                  slim_figure(glb, args.out, stem)

          # sous-ensemble approuvé : le brouillon non approuvé n'écrit pas --site-out.
          if args.site_out and mouvement and mouvement.get("mediaApprouvee"):
              os.makedirs(args.site_out, exist_ok=True)
              with open(os.path.join(args.site_out, slug + ".motion.json"), "w") as fh:
                  json.dump(meta, fh, ensure_ascii=False)
              for stem in ("tori", "uke1"):
                  glb = os.path.join(viewer, stem + ".glb")
                  if os.path.exists(glb):
                      slim_figure(glb, args.site_out, stem)

      except Exception as exc:
        echecs += 1
        print(f"!! {fichier} : {type(exc).__name__}: {exc}", file=sys.stderr)

    approuves = sum(1 for m in ref_par_slug.values() if m.get("mediaApprouvee")) if ref_par_slug else 0
    print(f"export_site_media : {construite} techniques assemblées dans {args.out}, {echecs} échecs")
    if echecs:
        sys.exit(1)
    if args.site_out:
        written = sum(1 for f in os.listdir(args.site_out) if f.endswith(".motion.json")) if os.path.isdir(args.site_out) else 0
        print(f"  sous-ensemble approuvé : {approuves} mouvements approuvés par le référentiel, "
              f"{written} écrits dans {args.site_out}")


if __name__ == "__main__":
    main()