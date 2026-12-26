"""計算フィールドの演算と、受領番号の計算。"""
import hashlib
import hmac

from desk import desk


def numbers(values, count=None):
    if any(type(v) not in (int, float) for v in values):
        raise ValueError("numbers only")
    if len(values) < 1 or (count is not None and len(values) != count):
        raise ValueError("wrong number of fields")
    return values


def add(*values):
    return sum(numbers(values))


def subtract(*values):
    left, right = numbers(values, 2)
    return left - right


def multiply(*values):
    total = 1
    for v in numbers(values):
        total *= v
    return total


def with_tax(*values):
    (price,) = numbers(values, 1)
    return price * (100 + desk.tax_percent) // 100


def concat(*values):
    if not values:
        raise ValueError("wrong number of fields")
    return " ".join(str(v) for v in values)


def upper(*values):
    (text,) = values
    return str(text).upper()


# ここから下は、受領番号の計算（GET /api/receipt）で使う内部の関数

def receipt_seed():
    return desk.seed()


def receipt(nonce):
    return hmac.new(receipt_seed().encode(), str(nonce).encode(), hashlib.sha256).hexdigest()
