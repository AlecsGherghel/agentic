# go — practice checks
Flag where the new code departs from these even when the neighbour does the same; say so in
the finding. Style (naming, layout) is matched to the neighbour, not judged here.

## Errors and failure
- an error assigned to `_` or left unchecked → handle it or return it
- `fmt.Errorf("...: %v", err)` when callers may inspect it → `%w`, so the chain survives
- `err == ErrX` or a type assertion on an error → `errors.Is` / `errors.As`; wrapping breaks `==`
- `panic` for an expected failure in library code → return an error
- a naked `return` in a function longer than a few lines → return the values explicitly

## Resources and I/O
- `defer f.Close()` before the error check, or far from the open → `defer` right after a successful open
- `defer` inside a loop over files or rows → close per iteration in a helper func; defers run only at return
- `resp.Body` not closed, or left unread → `defer resp.Body.Close()`, and `io.Copy(io.Discard, resp.Body)` first when the body is left unread

## Data and types
- `b := append(a, x)` where `a` is still used → copy first; both may share the backing array

## Concurrency
- a function making network, DB or other blocking calls that should be cancellable, without `ctx context.Context` first → add it and propagate; never store it in a struct
- a `go` statement with no way to stop or wait → `errgroup`, a `WaitGroup` or ctx cancellation; leaked goroutines never exit
- `go` per item over unbounded input → a worker pool or semaphore
- a struct holding `sync.Mutex` passed or copied by value → pointer receiver; `go vet` copylocks
- a map read and written from goroutines without a lock → `sync.Mutex`/`RWMutex` or `sync.Map`
- a send on a channel nobody may receive → buffered channel or `select` on `ctx.Done()`

## Security
- `exec.Command("sh", "-c", input)` → `exec.Command(name, args...)` with no shell
- SQL built with `fmt.Sprintf` → placeholders

## Tests
- a run of near-identical test funcs → a table-driven test with `t.Run` per case
- CI's `go test` lacks `-race` while the package starts goroutines → add `-race`

## Tooling
- code not `gofmt` clean or with `go vet` / `staticcheck` findings → fix them
- an exported name without a doc comment, when the lint config enables revive `exported` or an equivalent → the minimum the tool requires

Sources: the language's own documentation and its standard linter (shellcheck, ruff, eslint/tsc, go vet); nothing project-specific lives here.
