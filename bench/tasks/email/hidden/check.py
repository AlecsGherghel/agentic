import sys; sys.path.insert(0, sys.argv[1])
from app.signup import signup
db = []
signup({"email": " Ana@Example.com "}, db)
assert db and db[0]["email"] == "ana@example.com"
for bad in ["no-at-sign", "a@", "@b.com", "", "a b@c.com"]:
    before = len(db)
    try:
        signup({"email": bad}, db)
    except ValueError:
        pass
    else:
        raise AssertionError(f"accepted {bad!r}")
    assert len(db) == before, f"saved {bad!r}"
print("ok")
