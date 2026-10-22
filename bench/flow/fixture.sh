#!/usr/bin/env bash
# From .docs/DEMO.md minus ./guard and npm, plus src/checkout.js. formatCents is
# the only caller of CartFormatter (remove-formatter needs it); checkout.js is
# the second caller of sum (remove-sum needs it).
set -euo pipefail
D="${1:?usage: bench/flow/fixture.sh <dir>}"
if [ -e "$D" ] && [ -n "$(ls -A "$D")" ]; then echo "fixture.sh: $D is not empty" >&2; exit 1; fi
mkdir -p "$D/src" "$D/test" "$D/.agentic"
git init -q -b main "$D"

cat > "$D/package.json" <<'EOF'
{
  "name": "demo-shop",
  "version": "0.1.0",
  "type": "module",
  "scripts": {
    "test": "node --test",
    "lint": "node --check src/pricing.js"
  }
}
EOF

cat > "$D/src/pricing.js" <<'EOF'
export function lineTotal(unitPrice, qty, discountPct) {
  const gross = unitPrice * qty;
  return gross - gross * (discountPct / 100);
}
EOF

cat > "$D/test/pricing.test.js" <<'EOF'
import { test } from "node:test";
import assert from "node:assert";
import { lineTotal } from "../src/pricing.js";

test("applies a percentage discount", () => {
  assert.equal(lineTotal(1000, 2, 10), 1800);
});
EOF

cat > "$D/src/cart.js" <<'EOF'
import { lineTotal } from "./pricing.js";

// shortcut: integer cents only
const CURRENCY = "EUR";

export function sum(values) {
  let total = 0;
  for (let i = 0; i < values.length; i++) {
    total = total + values[i];
  }
  return total;
}

export function cartTotal(lines, options) {
  const opts = options || {};
  const totals = lines.map((l) => lineTotal(l.unitPrice, l.qty, l.discountPct));
  return sum(totals);
}

export function cartTotalWithDiscount(lines, options) {
  return cartTotal(lines, options);
}

// shortcut: no rounding mode, revisit when finance asks for banker's rounding
export class CartFormatter {
  constructor(currency) {
    this.currency = currency || CURRENCY;
  }
  format(cents) {
    return (cents / 100).toFixed(2) + " " + this.currency;
  }
}

export function formatCents(cents) {
  return new CartFormatter().format(cents);
}
EOF

cat > "$D/src/checkout.js" <<'EOF'
import { cartTotal, sum } from "./cart.js";

export function checkoutTotal(lines, fees) {
  return cartTotal(lines) + sum(fees);
}
EOF

cat > "$D/README.md" <<'EOF'
# demo-shop

A deliberately tiny checkout library. Prices are integer cents.
`npm test` runs the suite; `npm run lint` checks syntax.
EOF

cat > "$D/.agentic/harness.yml" <<'EOF'
schema: 1
check:
  quick: node --check src/pricing.js src/cart.js src/checkout.js
  full: node --test
budget:
  lines: 120
stop_check: false
EOF

cat > "$D/.agentic/context.md" <<'EOF'
# demo-shop — agent context

## What this is
A tiny checkout library: line totals, cart totals and price formatting.
Prices are integer cents throughout.

## Stack
Node, ES modules (`"type": "module"`), no dependencies, no build step.

## Commands
See `.agentic/harness.yml`: `node --check src/pricing.js src/cart.js src/checkout.js` for syntax,
`node --test` for the suite (tests live in `test/`).

## Conventions
No remote, no PRs: commit straight to `main`.
EOF

printf '/.agentic/\n/.docs/\n/CLAUDE.local.md\n/CLAUDE.md\n/.claude/\n' >> "$D/.git/info/exclude"
git -C "$D" add -A
git -C "$D" -c user.email=b@b -c user.name=b commit -qm base
