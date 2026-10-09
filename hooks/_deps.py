import json, os, re, subprocess, sys

NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")


def pep508(spec):
    m = NAME.match(spec.strip())
    return m.group(0).lower().replace("_", "-") if m else None


def toml(text):
    import tomllib
    return tomllib.loads(text)


def names(base, text):
    if base == "package.json":
        d = json.loads(text)
        return {k for s in ("dependencies", "devDependencies", "peerDependencies", "optionalDependencies")
                for k in (d.get(s) or {})}
    if base.startswith("requirements") and base.endswith(".txt"):
        out = set()
        for line in text.splitlines():
            line = line.split("#", 1)[0].strip()
            if line and not line.startswith("-"):
                out.add(pep508(line))
        return out - {None}
    if base == "pyproject.toml":
        d = toml(text)
        project = d.get("project", {})
        specs = list(project.get("dependencies", []))
        for group in (project.get("optional-dependencies", {}), d.get("dependency-groups", {})):
            for v in group.values():
                specs += [s for s in v if isinstance(s, str)]
        out = {pep508(s) for s in specs}
        poetry = d.get("tool", {}).get("poetry", {})
        out |= set(poetry.get("dependencies", {})) - {"python"}
        for g in poetry.get("group", {}).values():
            out |= set(g.get("dependencies", {}))
        return out - {None}
    if base == "Cargo.toml":
        d = toml(text)
        return {k for s in ("dependencies", "dev-dependencies", "build-dependencies") for k in d.get(s, {})}
    if base == "go.mod":
        out, block = set(), False
        for line in text.splitlines():
            line = line.strip()
            if line.startswith("require ("):
                block = True
            elif block and line == ")":
                block = False
            elif (block or line.startswith("require ")) and "// indirect" not in line:
                parts = line.removeprefix("require ").split()
                if len(parts) >= 2:
                    out.add(parts[0])
        return out
    if base == "Gemfile":
        return set(re.findall(r"""^\s*gem\s+['"]([^'"]+)""", text, re.M))
    return None


root, path = os.path.realpath(sys.argv[1]), os.path.realpath(sys.argv[2])
rel = os.path.relpath(path, root)
old = subprocess.run(["git", "-C", root, "show", f"HEAD:{rel}"], capture_output=True, text=True)
# A manifest git has never seen is a new project, not growth.
if old.returncode != 0:
    raise SystemExit
try:
    base = os.path.basename(path)
    before, after = names(base, old.stdout), names(base, open(path).read())
except Exception:
    raise SystemExit
for name in sorted((after or set()) - (before or set())):
    print(f"{rel}\t{name}")
