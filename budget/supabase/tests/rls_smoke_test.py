#!/usr/bin/env python3
"""Spendwise RLS + repository smoke test (integration).

Runs against a LIVE Supabase project. Signs up throwaway test users and asserts:
  * signup returns a session (email confirmation must be OFF for dev)
  * the signup trigger auto-creates a profiles row
  * group create + owner membership
  * RLS isolation: a non-member CANNOT read another user's group / profile / expense
  * the splits sum-to-total trigger ACCEPTS balanced and REJECTS unbalanced splits

Note: creating a shared_expense uses Prefer: return=minimal with a client-side id.
The shared_expenses SELECT policy (can_see_expense) re-queries the table and, as a
STABLE function, can't see the in-flight row during INSERT...RETURNING (raises
42501). The app's expenseRepository.createExpense uses the same minimal pattern.

Usage (PowerShell):
  $env:SUPABASE_URL="https://<ref>.supabase.co"
  $env:SUPABASE_ANON_KEY="sb_publishable_..."   # public key is fine
  python budget/supabase/tests/rls_smoke_test.py
"""
import json
import os
import time
import urllib.error
import urllib.request

URL = os.environ["SUPABASE_URL"].rstrip("/")
KEY = os.environ["SUPABASE_ANON_KEY"]
UA = "Mozilla/5.0 (Spendwise-Test)"

passed = failed = 0


def check(name, cond):
    global passed, failed
    if cond:
        passed += 1
        print(f"PASS  {name}")
    else:
        failed += 1
        print(f"FAIL  {name}")


def call(method, path, token=None, body=None, prefer=None):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"apikey": KEY, "Content-Type": "application/json", "User-Agent": UA,
               "Authorization": f"Bearer {token or KEY}"}
    if prefer:
        headers["Prefer"] = prefer
    req = urllib.request.Request(URL + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req) as resp:
            t = resp.read().decode()
            return resp.status, (json.loads(t) if t else None)
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


def signup(email, pw):
    return call("POST", "/auth/v1/signup", body={"email": email, "password": pw})


ts = str(int(time.time()))
sA, bA = signup(f"rls-a-{ts}@spendwise-test.dev", "Test123456!")
sB, bB = signup(f"rls-b-{ts}@spendwise-test.dev", "Test123456!")
check("signup A returns a session (email confirmation OFF)",
      isinstance(bA, dict) and bA.get("access_token"))
check("signup B returns a session", isinstance(bB, dict) and bB.get("access_token"))
if not (isinstance(bA, dict) and bA.get("access_token")):
    print("Cannot continue. Response A:", bA)
    raise SystemExit(1)

tokA, tokB = bA["access_token"], bB["access_token"]
uidA, uidB = bA["user"]["id"], bB["user"]["id"]

s, prof = call("GET", f"/rest/v1/profiles?id=eq.{uidA}&select=id", token=tokA)
check("A's profile auto-created on signup", isinstance(prof, list) and len(prof) == 1)

s, grp = call("POST", "/rest/v1/groups", token=tokA, prefer="return=representation",
              body={"name": "Trip", "group_type": "trip", "default_currency": "USD",
                    "created_by": uidA})
check("A can create a group", s == 201 and isinstance(grp, list) and grp)
gid = grp[0]["id"] if (isinstance(grp, list) and grp) else None
s, _ = call("POST", "/rest/v1/group_members", token=tokA,
            body={"group_id": gid, "user_id": uidA, "role": "owner"})
check("A joins own group as owner", s in (201, 200, 204))

s, gA = call("GET", f"/rest/v1/groups?id=eq.{gid}&select=id", token=tokA)
check("A can read own group", isinstance(gA, list) and len(gA) == 1)
s, gB = call("GET", f"/rest/v1/groups?id=eq.{gid}&select=id", token=tokB)
check("RLS: B canNOT read A's group", isinstance(gB, list) and len(gB) == 0)
s, pB = call("GET", f"/rest/v1/profiles?id=eq.{uidA}&select=id", token=tokB)
check("RLS: B canNOT read A's profile", isinstance(pB, list) and len(pB) == 0)

s, _ = call("POST", "/rest/v1/group_members", token=tokA,
            body={"group_id": gid, "user_id": uidB, "role": "member"})
check("owner A can add member B", s in (201, 200, 204))

import uuid as _uuid
eid = str(_uuid.uuid4())
s, _ = call("POST", "/rest/v1/shared_expenses", token=tokA, prefer="return=minimal",
            body={"id": eid, "group_id": gid, "description": "Dinner",
                  "total_amount": 30.00, "currency": "USD", "paid_by": uidA,
                  "split_type": "equal", "created_by": uidA})
check("A can create a shared expense", s in (201, 200, 204))
s, _ = call("POST", "/rest/v1/expense_splits", token=tokA,
            body=[{"expense_id": eid, "user_id": uidA, "owed_amount": 15.00},
                  {"expense_id": eid, "user_id": uidB, "owed_amount": 15.00}])
check("trigger ACCEPTS balanced splits (15+15=30)", s in (201, 200, 204))

eid2 = str(_uuid.uuid4())
call("POST", "/rest/v1/shared_expenses", token=tokA, prefer="return=minimal",
     body={"id": eid2, "group_id": gid, "description": "Bad", "total_amount": 30.00,
           "currency": "USD", "paid_by": uidA, "split_type": "equal", "created_by": uidA})
sbad, _ = call("POST", "/rest/v1/expense_splits", token=tokA,
               body=[{"expense_id": eid2, "user_id": uidA, "owed_amount": 10.00},
                     {"expense_id": eid2, "user_id": uidB, "owed_amount": 10.00}])
check("trigger REJECTS unbalanced splits (10+10 != 30)", sbad >= 400)

sC, bC = signup(f"rls-c-{ts}@spendwise-test.dev", "Test123456!")
tokC = bC.get("access_token") if isinstance(bC, dict) else None
if tokC:
    s, eC = call("GET", f"/rest/v1/shared_expenses?id=eq.{eid}&select=id", token=tokC)
    check("RLS: non-member C canNOT read the group's expense",
          isinstance(eC, list) and len(eC) == 0)

print(f"\n==== {passed} passed, {failed} failed ====")
raise SystemExit(0 if failed == 0 else 1)
