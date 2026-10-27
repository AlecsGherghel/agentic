# python — practice checks
Flag where the new code departs from these even when the neighbour does the same; say so in
the finding. Style (naming, layout) is matched to the neighbour, not judged here.

## Errors and failure
- bare `except:` → name the exception; it also catches `KeyboardInterrupt` and `SystemExit`
- `except Exception: pass` or a silent `continue` → catch the narrow type, and log or re-raise; not in code that must fail open (a hook, a best-effort helper)
- `raise NewError(...)` inside an `except` → `raise NewError(...) from err`, so the cause survives
- `subprocess.run(..., shell=True)` with interpolated input → a list argv
- `subprocess.run` whose failure matters, with neither `check=True` nor a returncode test → add one

## Resources and I/O
- `open()` without `with`, or a lock taken without `with` → a context manager, so it closes on error
- paths built with `+` or `os.path` string juggling in new code → `pathlib.Path`
- `print` for diagnostics in a library → `logging`; in a script or hook → `sys.stderr`

## Data and types
- a mutable default argument (`def f(x=[])`, `{}`) → `None` and create inside; the default is shared across calls
- `%` or `.format` in new code → f-strings, except logging calls, which keep lazy `%s` arguments
- `if k in d: v = d[k] else: …` → `d.get(k, default)`; building a dict of lists by hand → `setdefault` or `defaultdict`
- `range(len(xs))` indexing → `enumerate`, or `zip` for parallel lists (`strict=True` when lengths must match)
- a loop that only appends a transform → a comprehension, when it stays one readable line
- a tuple or dict with fixed fields passed between functions → a `dataclass` or `NamedTuple`, unless it is serialised as JSON as-is
- a public function at a module boundary without type hints → annotate arguments and return
- naive `datetime.now()` / `utcnow()` → `datetime.now(timezone.utc)`; never mix naive and aware
- `float` for money → `Decimal` or integer minor units; round once, at the edge

## Security
- `eval`/`exec`/`pickle.loads`/`yaml.load` on input → `json`, `ast.literal_eval`, `yaml.safe_load`
- `assert` to validate input or arguments → raise `ValueError`/`TypeError`; `python -O` strips asserts
- a script run over untrusted directories without `-I` or a fixed `sys.path` → `python3 -I`; the script's dir and cwd shadow stdlib modules
- SQL built with f-strings or `%` → parameterised queries

## Tests
- a test that patches the function under test, or asserts only that a mock was called → assert the observable result

## Tooling
- new code ruff flags (unused import, shadowed builtin, `B006`, `E711`, `E722`) → fix rather than add a `noqa`; a needed `noqa` names the rule

Sources: the language's own documentation and its standard linter (shellcheck, ruff, eslint/tsc, go vet); nothing project-specific lives here.
