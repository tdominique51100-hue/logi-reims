"""Vérification des mises à jour : comparaison avec la dernière publication GitHub."""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import logi_convergences as lc  # noqa: E402

RACINE = Path(__file__).resolve().parents[1]


def _publication(tag, *noms, **autres):
    return {
        "tag_name": tag, "html_url": f"https://github.com/x/releases/tag/{tag}", "body": "Nouveautés",
        "assets": [{"name": n, "browser_download_url": f"https://github.com/x/releases/download/{tag}/{n}"} for n in noms],
        **autres,
    }


def test_numeros_de_version():
    assert lc.parse_version("v1.2.3") == (1, 2, 3)
    assert lc.parse_version("1.10") == (1, 10, 0)
    assert lc.parse_version("version 2") is None and lc.parse_version(None) is None
    assert lc.parse_version("1.10.0") > lc.parse_version("1.9.9")


def test_version_plus_recente_avec_lien_direct():
    maj = lc.newer_release(_publication("v1.2.0", "Logi_Reims_TrainTracker_Portable.exe", "Logi_Reims_Android.apk"),
                           "1.1.0", "Logi_Reims_TrainTracker_Portable.exe")
    assert maj["version"] == "1.2.0" and maj["notes"] == "Nouveautés"
    assert maj["download"].endswith("/v1.2.0/Logi_Reims_TrainTracker_Portable.exe")


def test_fichier_absent_renvoie_vers_la_page():
    maj = lc.newer_release(_publication("v1.2.0", "Logi_Reims_Android.apk"), "1.1.0", "Logi_Reims_Complet_Portable.exe")
    assert maj["download"] == maj["page"]


def test_rien_de_neuf():
    assert lc.newer_release(_publication("v1.1.0"), "1.1.0", "x.exe") is None
    assert lc.newer_release(_publication("v1.0.9"), "1.1.0", "x.exe") is None
    assert lc.newer_release(_publication("v9.0.0", prerelease=True), "1.1.0", "x.exe") is None
    assert lc.newer_release(_publication("pas-une-version"), "1.1.0", "x.exe") is None
    assert lc.newer_release(None, "1.1.0", "x.exe") is None


def test_verification_par_le_reseau(monkeypatch):
    monkeypatch.setattr(lc, "http_get_json", lambda *a, **k: (_publication("v9.0.0", lc.update_asset_name()), None))
    maj, erreur = lc.check_for_update("1.1.0")
    assert erreur is None and maj["version"] == "9.0.0"
    monkeypatch.setattr(lc, "http_get_json", lambda *a, **k: (None, "HTTP 404"))
    assert lc.check_for_update("1.1.0") == (None, None)  # aucune version publiée
    monkeypatch.setattr(lc, "http_get_json", lambda *a, **k: (None, "proxy (HTTP 407)"))
    assert lc.check_for_update("1.1.0") == (None, "proxy (HTTP 407)")


def test_meme_version_sur_pc_et_android():
    pubspec = (RACINE / "mobile" / "pubspec.yaml").read_text(encoding="utf-8")
    dart = (RACINE / "mobile" / "lib" / "version.dart").read_text(encoding="utf-8")
    assert re.search(r"^version:\s*([\d.]+)\+\d+", pubspec, re.M).group(1) == lc.APP_VERSION
    assert re.search(r"versionAppli = '([\d.]+)'", dart).group(1) == lc.APP_VERSION
