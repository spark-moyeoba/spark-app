#!/usr/bin/env python3
"""Check the shared specification corpus, not the production client or backend."""

import datetime
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parent
WHITE_SPACE = frozenset(
    list(range(0x09, 0x0E))
    + [0x20, 0x85, 0xA0, 0x1680]
    + list(range(0x2000, 0x200B))
    + [0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
)
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
TIMESTAMP = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{6}Z")


def require(condition):
    if not condition:
        raise ValueError("contract mismatch")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result)
        result[key] = value
    return result


def reject_constant(_):
    raise ValueError("non-JSON number")


def parse(raw):
    return json.loads(raw, object_pairs_hook=unique_object, parse_constant=reject_constant)


def keys(value, expected):
    require(type(value) is dict and set(value) == set(expected.split()))


def nonblank(value):
    require(type(value) is str and any(ord(c) not in WHITE_SPACE for c in value))


def uuid(value):
    require(type(value) is str and UUID.fullmatch(value) is not None)


def member(value):
    keys(value, "account_id display_name")
    uuid(value["account_id"])
    nonblank(value["display_name"])


def validate_wire(case):
    value = parse(case["json"])
    surface = case["surface"]
    if surface == "reconcile_request":
        keys(value, "initial_display_name initial_email_address")
        for seed in value.values():
            if seed is not None:
                nonblank(seed)
    elif surface == "complete_request":
        keys(value, "display_name")
        nonblank(value["display_name"])
    elif surface == "member":
        member(value)
    elif surface in ("result", "completion_result"):
        require(type(value) is dict)
        require(type(value.get("contract_version")) is int and value["contract_version"] == 1)
        uuid(case["session_account_id"])
        if value.get("state") == "requires_display_name":
            require(surface == "result")
            keys(value, "contract_version state account_id")
            uuid(value["account_id"])
            require(value["account_id"] == case["session_account_id"])
        else:
            keys(value, "contract_version state profile")
            require(value["state"] == "ready")
            profile = value["profile"]
            keys(profile, "member email_address effective_entitlement")
            member(profile["member"])
            require(profile["member"]["account_id"] == case["session_account_id"])
            if profile["email_address"] is not None:
                nonblank(profile["email_address"])
            entitlement = profile["effective_entitlement"]
            keys(entitlement, "plan active_launch_promotion")
            require(entitlement["plan"] in ("free", "pro"))
            promotion = entitlement["active_launch_promotion"]
            if promotion is not None:
                require(entitlement["plan"] == "pro")
                keys(promotion, "expires_at")
                expiry = promotion["expires_at"]
                require(type(expiry) is str and TIMESTAMP.fullmatch(expiry) is not None)
                datetime.datetime.strptime(expiry, "%Y-%m-%dT%H:%M:%S.%fZ")
    else:
        raise AssertionError("unknown fixture surface")
    return mapped_value(surface, value)


def mapped_value(surface, value):
    """Language-neutral expected values for consumers to assert after mapping."""
    if surface == "reconcile_request":
        return {"initialDisplayName": value["initial_display_name"],
                "initialEmailAddress": value["initial_email_address"]}
    if surface == "complete_request":
        return {"displayName": value["display_name"]}
    if surface == "member":
        return {"id": value["account_id"], "displayName": value["display_name"]}
    if value["state"] == "requires_display_name":
        return {"state": "requires_display_name", "accountID": value["account_id"]}
    profile = value["profile"]
    entitlement = profile["effective_entitlement"]
    promotion = entitlement["active_launch_promotion"]
    return {"state": "ready", "profile": {
        "member": mapped_value("member", profile["member"]),
        "emailAddress": profile["email_address"],
        "effectiveEntitlement": {
            "plan": entitlement["plan"],
            "activeLaunchPromotion": None if promotion is None else {
                "expiresAt": promotion["expires_at"]},
        },
    }}


def expected_error(case):
    source = case["source"]
    if source != "http":
        return {
            "authorization_cancelled": "authorizationCancelled",
            "provider_rejected": "unauthenticated",
            "transport_unavailable": "transportUnavailable",
            "timeout": "transportUnavailable",
        }[source]
    status = case["http_status"]
    if status == 401:
        return "unauthenticated"
    try:
        body = parse(case["body"])
        code = body.get("code") if type(body) is dict else None
    except ValueError:
        code = None
    typed = {
        "MV001": "invalidDisplayName",
        "MV002": "invalidInitialEmail",
        "MV003": "displayNameAlreadyCompleted",
        "MV004": "backendConfiguration",
        "MV005": "backendInvariant",
    }
    if type(code) is str and code in typed:
        return typed[code]
    if status in (500, 502, 503, 504):
        return "transportUnavailable"
    return "contractFailure"


def load(name):
    corpus = parse((ROOT / name).read_text())
    require(corpus["contract"] == "account-v1")
    cases = corpus["cases"]
    require(bool(cases) and len({c["id"] for c in cases}) == len(cases))
    return cases


class AccountContractCorpusTests(unittest.TestCase):
    def test_wire_fixtures(self):
        cases = load("wire-fixtures.json")
        for case in cases:
            with self.subTest(id=case["id"]):
                self.assertIs(type(case["accept"]), bool)
                if case["accept"]:
                    self.assertEqual(validate_wire(case), case["expected"])
                else:
                    self.assertTrue(case["reason"])
                    with self.assertRaises(ValueError):
                        validate_wire(case)
        for surface in ("reconcile_request", "complete_request", "result", "completion_result", "member"):
            self.assertEqual({c["accept"] for c in cases if c["surface"] == surface}, {True, False})

    def test_error_fixtures(self):
        for case in load("error-fixtures.json"):
            with self.subTest(id=case["id"]):
                self.assertEqual(expected_error(case), case["expected"])

    def test_rpc_specification_references(self):
        # This checks only specification integrity. No RPC or DB is executed here.
        wire = {c["id"]: c for c in load("wire-fixtures.json")}
        errors = {c["id"] for c in load("error-fixtures.json")}
        for case in load("rpc-cases.json"):
            with self.subTest(id=case["id"]):
                self.assertTrue(case["given"])
                self.assertTrue(case["when"])
                self.assertTrue(case["then"])
                self.assertIn(case["layer"], ("database", "http", "database+http"))
                self.assertIn(case["mutation"], ("atomic", "none", "unchanged-on-replay", "rollback", "unknown-until-reconcile"))
                for ref in case["wire_refs"]:
                    self.assertIn(ref, wire)
                for ref in case["error_refs"]:
                    self.assertIn(ref, errors)


if __name__ == "__main__":
    for filename in ("wire-fixtures.json", "error-fixtures.json", "rpc-cases.json"):
        print(f"{filename}: {len(load(filename))} specification cases", flush=True)
    print("RPC cases are reference-checked only; backend behavior is not executed.", flush=True)
    unittest.main(verbosity=2)
