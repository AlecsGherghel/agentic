import sys; sys.path.insert(0, sys.argv[1])
from app.util import parse_duration
assert parse_duration("1h30m") == 5400
assert parse_duration("45s") == 45
assert parse_duration("2h") == 7200
assert parse_duration("1h2m3s") == 3723
print("ok")
