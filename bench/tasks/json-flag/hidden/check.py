import io, json, sys, contextlib; sys.path.insert(0, sys.argv[1])
from app import report
buf = io.StringIO()
with contextlib.redirect_stdout(buf): report.main(["--json"])
assert json.loads(buf.getvalue()) == report.ROWS, buf.getvalue()
buf = io.StringIO()
with contextlib.redirect_stdout(buf): report.main([])
assert buf.getvalue().splitlines()[0].split() == ["A1", "Widget", "12"], buf.getvalue()
print("ok")
