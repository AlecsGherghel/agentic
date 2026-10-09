from app.money import to_cents


def cart_total(prices):
    return sum(to_cents(p) for p in prices)
