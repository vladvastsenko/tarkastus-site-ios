"""Read-only Site directory planning. NOT an importer, authenticator, or CLI.
Caller must authenticate the complete container, ensure app=tarkastus.site,
appSchema=1, no attachments and verify the sole records hash/body before parsing.
Never log inputs or plans: resulting cards contain private data.
"""
import json
import re
from dataclasses import dataclass

APPLICATION = "tarkastus.site"
MAX_BYTES = 4 * 1024 * 1024
MAX_ROWS = 10_000
MAX_TEXT = 4096
ID = re.compile(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\Z")
COUNTRY = re.compile(r"[A-Z]{2}\Z")
_ROOT = frozenset(("schemaVersion", "application", "inspectors", "clients", "sites"))
_CLIENT = frozenset(("id", "name", "contact"))
_SITE = frozenset(("id", "clientId", "name", "street", "city", "country"))


class InvalidDirectory(ValueError):
    """Intentionally contains no identifiers, names, paths, or raw content."""


def _need(condition, reason="Invalid Site directory"):
    if not condition:
        raise InvalidDirectory(reason)


def _object(pairs):
    values = {}
    for key, value in pairs:
        _need(key not in values, "Duplicate JSON key")
        values[key] = value
    return values


def _bad_number(_):
    raise InvalidDirectory("Invalid number")


def _text(value):
    _need(isinstance(value, str) and "\x00" not in value)
    try:
        _need(len(value.encode("utf-8")) <= MAX_TEXT)
    except UnicodeError:
        raise InvalidDirectory("Invalid Unicode") from None
    return value


def _id(value):
    _need(ID.fullmatch(_text(value)) is not None, "Invalid stable ID")
    return value.lower()


@dataclass(frozen=True)
class Client:
    id: str
    name: str
    contact: str


@dataclass(frozen=True)
class Site:
    id: str
    client_id: str
    name: str
    street: str
    city: str
    country: str


@dataclass(frozen=True)
class Directory:
    clients: tuple[Client, ...]
    sites: tuple[Site, ...]


def parse(payload: bytes) -> Directory:
    _need(isinstance(payload, bytes) and 0 < len(payload) <= MAX_BYTES, "Invalid record size")
    try:
        data = json.loads(payload.decode("utf-8"), object_pairs_hook=_object,
                          parse_float=_bad_number, parse_constant=_bad_number)
    except (UnicodeError, RecursionError, ValueError):
        raise InvalidDirectory("Invalid Site directory JSON") from None
    _need(isinstance(data, dict) and data.keys() == _ROOT)
    _need(type(data["schemaVersion"]) is int and data["schemaVersion"] == 1, "Unsupported Site schema")
    _need(data["application"] == APPLICATION, "Wrong application")
    _need(isinstance(data["inspectors"], list) and not data["inspectors"], "Inspector directory unsupported in Site")
    raw_clients, raw_sites = data["clients"], data["sites"]
    _need(isinstance(raw_clients, list) and isinstance(raw_sites, list))
    _need(len(raw_clients) + len(raw_sites) <= MAX_ROWS, "Too many cards")
    clients, sites = [], []
    client_ids, site_ids = set(), set()
    for row in raw_clients:
        _need(isinstance(row, dict) and row.keys() == _CLIENT)
        key = _id(row["id"])
        name, contact = _text(row["name"]), _text(row["contact"])
        _need(name.strip() and key not in client_ids)
        client_ids.add(key)
        clients.append(Client(key, name, contact))
    for row in raw_sites:
        _need(isinstance(row, dict) and row.keys() == _SITE)
        key, parent = _id(row["id"]), _id(row["clientId"])
        name, street, city, country = (_text(row[k]) for k in ("name", "street", "city", "country"))
        _need(name.strip() and key not in site_ids and COUNTRY.fullmatch(country) is not None)
        _need(parent in client_ids, "Missing source client")
        site_ids.add(key)
        sites.append(Site(key, parent, name, street, city, country))
    return Directory(tuple(clients), tuple(sites))


@dataclass(frozen=True)
class Plan:
    expected_revision: str
    add_clients: tuple[Client, ...]
    add_sites: tuple[Site, ...]
    skipped: int
    conflicts: int

    @property
    def allowed(self) -> bool:
        return self.conflicts == 0

    def still_current(self, revision: str) -> bool:
        return self.allowed and self.expected_revision == revision


def plan(source: bytes, destination: bytes, expected_revision: str) -> Plan:
    """Compare two complete directory projections. No writes or overwrites.
    Native integration must acquire locks, recheck revision and current links,
    append clients then objects atomically, and leave all other storage intact.
    """
    _need(isinstance(expected_revision, str) and bool(expected_revision))
    before = parse(destination)
    incoming = parse(source)
    current_clients = {row.id: row for row in before.clients}
    current_sites = {row.id: row for row in before.sites}
    add_clients, add_sites = [], []
    skipped = conflicts = 0
    for target, added, records in ((current_clients, add_clients, incoming.clients),
                                   (current_sites, add_sites, incoming.sites)):
        for row in records:
            previous = target.get(row.id)
            if previous is None:
                added.append(row)
            elif previous == row:
                skipped += 1
            else:
                conflicts += 1
    if conflicts:
        return Plan(expected_revision, (), (), skipped, conflicts)
    return Plan(expected_revision, tuple(add_clients), tuple(add_sites), skipped, 0)
