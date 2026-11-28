"""Tests de l'accès réseau tolérant aux postes d'entreprise (sans réseau réel)."""
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import logi_convergences as lc  # noqa: E402

DATA = (ROOT / "tests" / "donnees" / "tchoo_reims_deparr.json").read_text(encoding="utf-8")


@pytest.fixture(autouse=True)
def ordre_initial(monkeypatch):
    monkeypatch.setattr(lc, "_SYSTEM_FIRST", False)


def test_acces_direct_reussi(monkeypatch):
    monkeypatch.setattr(lc, "_direct_fetch", lambda url, h, t: (DATA, None))
    monkeypatch.setattr(lc, "_system_fetch", lambda url, h, t: pytest.fail("Windows ne doit pas être sollicité"))
    board, status = lc.fetch_tchoo_board()
    assert status == lc.TCHOO_OK
    assert board["delays"]["839210"]["minutes"] == 15


def test_repli_par_windows_puis_en_premier(monkeypatch):
    appels = []
    monkeypatch.setattr(lc, "_direct_fetch", lambda url, h, t: (appels.append("direct"), (None, "certificat HTTPS refusé"))[1])
    monkeypatch.setattr(lc, "_system_fetch", lambda url, h, t: (appels.append("windows"), (DATA, None))[1])
    board, status = lc.fetch_tchoo_board()
    assert status == lc.TCHOO_OK and board["departures"]
    assert appels == ["direct", "windows"]
    # Le relevé suivant passe d'abord par Windows (pas de délai inutile).
    appels.clear()
    lc.fetch_tchoo_board()
    assert appels == ["windows"]


def test_echec_explique(monkeypatch):
    monkeypatch.setattr(lc, "_direct_fetch", lambda url, h, t: (None, "HTTP 407 : le proxy demande une authentification"))
    monkeypatch.setattr(lc, "_system_fetch", lambda url, h, t: (None, "Accès refusé"))
    board, status = lc.fetch_tchoo_board()
    assert board is None
    assert status.startswith("Carto Tchoo inaccessible (")
    assert "accès direct : HTTP 407" in status and "via Windows : Accès refusé" in status


def test_page_de_blocage_html(monkeypatch):
    monkeypatch.setattr(lc, "_direct_fetch", lambda url, h, t: ("<html>Site bloqué</html>", None))
    monkeypatch.setattr(lc, "_system_fetch", lambda url, h, t: (None, None))
    data, cause = lc.http_get_json("https://exemple.invalid/api")
    assert data is None and "page de blocage" in cause


def test_parametres_dans_l_adresse(monkeypatch):
    vu = {}
    monkeypatch.setattr(lc, "_direct_fetch", lambda url, h, t: (vu.setdefault("url", url), (json.dumps({"ok": 1}), None))[1])
    data, _ = lc.http_get_json(lc.TCHOO_API_URL, params={"action": "deparr", "uic": "87171009"})
    assert data == {"ok": 1}
    assert vu["url"] == lc.TCHOO_API_URL + "?action=deparr&uic=87171009"


def test_explication_des_erreurs():
    req = pytest.importorskip("requests")
    assert "certificat" in lc._explain_network_error(req.exceptions.SSLError("x"))
    assert lc._explain_network_error(req.exceptions.ConnectTimeout("x")) == "délai dépassé"
    assert "DNS" in lc._explain_network_error(req.exceptions.ConnectionError("NameResolutionError"))


def test_hors_windows_pas_de_repli():
    if sys.platform != "win32":
        assert lc._system_fetch("https://exemple.invalid", {}, 1) == (None, None)
