import copy
import json
import unittest

from site_directory_transfer import InvalidDirectory, parse, plan

CID = "aaaaaaaa-1234-5000-9000-444444444444"
SID = "bbbbbbbb-1234-5000-9000-555555555555"
CID2 = "cccccccc-1234-5000-9000-222222222222"


def data(clients=(), sites=()):
    return dict(schemaVersion=1, application="tarkastus.site", inspectors=[],
                clients=list(clients), sites=list(sites))


def client(cid=CID, name="Synthetic"):
    return dict(id=cid, name=name, contact=" +358 0000 / example.invalid\nNotes ")


def site(cid=CID):
    return dict(id=SID, clientId=cid, name="Зона Ø", street="Street 1",
                city="Helsinki", country="FI")


def raw(obj):
    return json.dumps(obj, ensure_ascii=False).encode()


class SiteDirectoryTests(unittest.TestCase):
    def assert_rejected(self, obj):
        with self.assertRaises(InvalidDirectory):
            parse(raw(obj))

    def test_reverse_fixture_same_payload(self):
        android = data([client()], [site()])
        ios = data([client(CID.upper())], [site(CID.upper())])
        ios["sites"][0]["id"] = SID.upper()
        self.assertEqual(parse(raw(android)), parse(raw(ios)))
        for x, y in ((android, ios), (ios, android)):
            self.assertEqual(plan(raw(x), raw(y), "r1").skipped, 2)
        d = parse(raw(android))
        self.assertEqual(d.clients[0].contact, android["clients"][0]["contact"])
        self.assertEqual((d.sites[0].street, d.sites[0].city, d.sites[0].country),
                         ("Street 1", "Helsinki", "FI"))

    def test_append_missing_parent_from_source_in_order(self):
        result = plan(raw(data([client()], [site()])), raw(data()), "r1")
        self.assertTrue(result.allowed)
        self.assertTrue(result.still_current("r1"))
        self.assertFalse(result.still_current("r2"))
        self.assertEqual(result.add_clients[0].id, result.add_sites[0].client_id)

    def test_append_to_equal_existing_client(self):
        result = plan(raw(data([client()], [site()])), raw(data([client(CID.upper())])), "r1")
        self.assertTrue(result.allowed)
        self.assertEqual(result.skipped, 1)
        self.assertEqual(result.add_sites[0].client_id, CID)

    def test_source_missing_parent_even_if_destination_has_it(self):
        with self.assertRaises(InvalidDirectory):
            plan(raw(data([], [site()])), raw(data([client()])), "r1")

    def test_conflict_blocks_every_addition_and_revision(self):
        dst = data([client()])
        incoming = data([client(name="Mismatch"), client(CID2)], [site(CID2)])
        old = copy.deepcopy(dst)
        result = plan(raw(incoming), raw(dst), "r1")
        self.assertFalse(result.still_current("r1"))
        self.assertEqual(result.conflicts, 1)
        self.assertFalse(result.add_clients or result.add_sites)
        self.assertEqual(dst, old)

    def test_same_name_different_ids_are_not_merged(self):
        result = plan(raw(data([client(CID2)])), raw(data([client()])), "r1")
        self.assertEqual(result.add_clients[0].id, CID2)

    def test_parent_change_conflicts(self):
        dst = data([client(), client(CID2)], [site()])
        incoming = data([client(), client(CID2)], [site(CID2)])
        self.assertEqual(plan(raw(incoming), raw(dst), "r1").conflicts, 1)

    def test_wrong_app_or_unsupported_version_or_unknown_key(self):
        for changed in (
            dict(application="tarkastus.cloud"), dict(schemaVersion=True), dict(schemaVersion=2),
            dict(inspectors=[{"id": CID}]), dict(inspectors={}), dict(attachments=[]),
        ):
            self.assert_rejected(data() | changed)

    def test_invalid_or_duplicate_ids_and_hidden_fields(self):
        self.assert_rejected(data([client(), client(CID.upper())]))
        self.assert_rejected(data([client("legacy-local-ID")]))
        self.assert_rejected(data([client() | {"inspectorId": SID}]))
        self.assert_rejected(data([client() | {"contact": "secret\x00"}]))
        self.assert_rejected(data([client()], [site() | {"country": "fi"}]))
        self.assert_rejected(data([client()], [site() | {"street": "a" * 4097}]))

    def test_non_json_and_duplicate_escaped_key(self):
        sample = raw(data())
        for payload in (
            b"\xef\xbb\xbf" + sample, sample + b"\x00", b"\xff", sample.replace(b"1,", b"1.0,"),
            sample.replace(b"\x22clients\x22", b'"clients":[],"cl\\u0069ents"'),
            sample.replace(b"\x22clients\x22", b'"clients":[],"clients"'),
            sample.replace(b"\x22clients\x22: []", b'"clients": [{"id":"'+CID.encode()+b'","name":"\\ud800","contact":""}]'),
        ):
            with self.assertRaises(InvalidDirectory):
                parse(payload)


if __name__ == "__main__":
    unittest.main()
