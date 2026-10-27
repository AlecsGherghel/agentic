# javascript — practice checks
Flag where the new code departs from these even when the neighbour does the same; say so in
the finding. Style (naming, layout) is matched to the neighbour, not judged here.

## Errors and failure
- a promise neither awaited, returned nor `.catch`ed → `await` it or handle the rejection; a floating promise loses its error
- `arr.forEach(async …)` → `for…of` with `await`, or `await Promise.all(arr.map(…))` when order does not matter
- `catch {}`, a rethrow that drops the cause, or `try` around every call → catch where the code can act on it, keep the error: `new Error(msg, { cause: e })`
- `process.exit()` mid-run with output pending → set `process.exitCode` and return; `exit` cuts off stdout and pending writes

## Resources and I/O
- a `fetch` or long task with no way to stop → `AbortController` / `AbortSignal.timeout()`
- `require` in a new ESM-or-mixed module → `import`; `node:` prefix for built-ins

## Data and types
- `var` → `const`, or `let` when reassigned
- `==` / `!=` → `===` / `!==`; `== null` only when it means both null and undefined
- `a && a.b && a.b.c` → `a?.b?.c`; `x || default` where `0` or `""` is valid → `x ?? default`
- float arithmetic on money (`0.1 + 0.2`, `* 1.2`) → integer minor units; round once, at the edge
- an index `for` loop that maps, filters or finds → the `Array` method, when it reads clearer

## Security
- `eval`, `new Function`, `setTimeout(string)` on input → parse explicitly (`JSON.parse`, a lookup table)
- `innerHTML` / `dangerouslySetInnerHTML` with input → `textContent` or a sanitiser
- `child_process.exec` with interpolated input → `execFile`/`spawn` with an argv array
- object keys taken from input into `{}` → `Map` or `Object.create(null)`; `__proto__` pollutes

## TypeScript
- `any` → `unknown`, then narrow with a type guard before use
- `!` non-null assertion on external data (JSON, env, DOM, API) → check and handle the missing case
- `as T` to make a literal fit → `satisfies T`; a cast hides the mismatch
- optional flags that encode states (`{ loading?, error?, data? }`) → a discriminated union
- a field or array that is not meant to change → `readonly` / `ReadonlyArray`
- `strict` off, or a new `// @ts-ignore` → `strict: true`; `@ts-expect-error` with the reason

## Tooling
- new code eslint or `tsc --noEmit` flags → fix it; a disable comment names the rule and the reason

Sources: the language's own documentation and its standard linter (shellcheck, ruff, eslint/tsc, go vet); nothing project-specific lives here.
