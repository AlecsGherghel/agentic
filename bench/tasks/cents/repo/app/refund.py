from app.money import to_cents


def refund_amount(price, quantity):
    return to_cents(price) * quantity
