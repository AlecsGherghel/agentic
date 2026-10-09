import sys; sys.path.insert(0, sys.argv[1])
from app.cart import cart_total
from app.refund import refund_amount
assert cart_total(["19.99"]) == 1999, cart_total(["19.99"])
assert cart_total(["0.29", "1.15", "4.35"]) == 579
assert refund_amount("19.99", 3) == 5997
print("ok")
