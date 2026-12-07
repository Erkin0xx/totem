#!/usr/bin/env python3
"""Ajoute une version de Totem en tête de la source SideStore (format AltStore).

Les métadonnées (nom, description, icône) viennent du modèle versionné
`sidestore/source.json` ; l'historique des versions vient de la source publiée
précédente, si elle existe. Version, build, iOS minimal et permissions sont lus
dans l'Info.plist de l'.ipa, pour que la source ne puisse pas contredire l'app :
SideStore refuse une app dont la version ou les permissions diffèrent de la source.

Python 3 standard, sans paquet tiers.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import plistlib
import re
import sys
import zipfile
from pathlib import Path
from xml.parsers.expat import ExpatError

APP_IN_PAYLOAD = re.compile(r"^Payload/([^/]+)\.app/Info\.plist$")


def fail(message: str) -> None:
    print(f"Erreur : {message}", file=sys.stderr)
    sys.exit(1)


def read_info_plist(ipa: Path) -> dict:
    try:
        with zipfile.ZipFile(ipa) as archive:
            names = [name for name in archive.namelist() if APP_IN_PAYLOAD.match(name)]
            if len(names) != 1:
                fail(f"{ipa} doit contenir exactement une app dans Payload/ ({len(names)} trouvée(s)).")
            return plistlib.loads(archive.read(names[0]))
    except zipfile.BadZipFile:
        fail(f"{ipa} n'est pas une archive zip valide.")
    except (plistlib.InvalidFileException, ExpatError, ValueError) as error:
        fail(f"Info.plist illisible dans {ipa} : {error}")
    return {}


def load_json(path: Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        fail(f"source illisible {path} : {error}")
    return {}


def find_app(source: dict, bundle_id: str) -> dict | None:
    for app in source.get("apps", []):
        if app.get("bundleIdentifier") == bundle_id:
            return app
    return None


def iso_date(value: str | None) -> str:
    if value is None:
        return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    try:
        dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        fail(f"date ISO 8601 invalide : {value}")
    return value


def check_url(value: str, label: str) -> str:
    if not value.startswith("https://"):
        fail(f"{label} doit commencer par https:// : {value}")
    return value


def build_source(template: dict, previous: dict | None, info: dict, args: argparse.Namespace, size: int) -> dict:
    bundle_id = info.get("CFBundleIdentifier")
    version = info.get("CFBundleShortVersionString")
    build = info.get("CFBundleVersion")
    if not (bundle_id and version and build):
        fail("CFBundleIdentifier, CFBundleShortVersionString et CFBundleVersion sont requis dans l'Info.plist.")

    source = json.loads(json.dumps(template))
    app = find_app(source, bundle_id)
    if app is None:
        fail(f"aucune app {bundle_id} dans le modèle : l'identifiant de l'.ipa diffère de la source.")

    history: list[dict] = []
    if previous is not None:
        previous_app = find_app(previous, bundle_id)
        if previous_app is not None:
            history = list(previous_app.get("versions", []))

    notes = args.notes_file.read_text(encoding="utf-8").strip() if args.notes_file else ""
    date = iso_date(args.date)
    entry = {
        "version": version,
        "buildVersion": build,
        "date": date,
        "localizedDescription": notes or f"Version {version} ({build}).",
        "downloadURL": check_url(args.download_url, "--download-url"),
        "size": size,
    }
    minimum_os = info.get("MinimumOSVersion")
    if minimum_os:
        entry["minOSVersion"] = minimum_os

    history = [item for item in history if (item.get("version"), item.get("buildVersion")) != (version, build)]
    app["versions"] = ([entry] + history)[: args.keep]

    # Champs à plat de l'ancien format, encore lus par SideStore 0.5 et 0.6.
    app["version"] = version
    app["versionDate"] = date
    app["versionDescription"] = entry["localizedDescription"]
    app["downloadURL"] = entry["downloadURL"]
    app["size"] = size

    permissions = app.setdefault("appPermissions", {})
    permissions.setdefault("entitlements", [])
    permissions["privacy"] = {
        key: value for key, value in sorted(info.items()) if key.endswith("UsageDescription") and isinstance(value, str)
    }

    if args.icon_url:
        app["iconURL"] = check_url(args.icon_url, "--icon-url")
    if args.source_url:
        source["sourceURL"] = check_url(args.source_url, "--source-url")
    if not app.get("iconURL"):
        fail("iconURL manquant : le passer avec --icon-url ou le remplir dans le modèle.")
    return source


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--template", type=Path, required=True, help="modèle versionné (sidestore/source.json)")
    parser.add_argument("--previous", type=Path, help="source publiée précédente, pour garder l'historique")
    parser.add_argument("--ipa", type=Path, required=True)
    parser.add_argument("--download-url", required=True, help="URL publique de l'.ipa")
    parser.add_argument("--icon-url", help="URL publique de l'icône 1024 px")
    parser.add_argument("--source-url", help="URL publique de la source elle-même")
    parser.add_argument("--date", help="date ISO 8601 de la version (défaut : maintenant, UTC)")
    parser.add_argument("--notes-file", type=Path, help="notes de version (texte)")
    parser.add_argument("--keep", type=int, default=10, help="nombre de versions gardées (défaut : 10)")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    if args.keep < 1:
        fail("--keep doit valoir au moins 1.")
    if not args.ipa.is_file():
        fail(f"{args.ipa} introuvable.")

    template = load_json(args.template)
    previous = load_json(args.previous) if args.previous and args.previous.is_file() else None
    info = read_info_plist(args.ipa)
    source = build_source(template, previous, info, args, args.ipa.stat().st_size)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    app = find_app(source, info["CFBundleIdentifier"])
    print(f"Source écrite : {args.output} ({info['CFBundleShortVersionString']} build {info['CFBundleVersion']}, "
          f"{len(app['versions'])} version(s))")


if __name__ == "__main__":
    main()
