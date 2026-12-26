"""架空の商品データと、アプリ内部のオブジェクト。値はすべて教材用の創作。"""
import os

RECORDS = [
    {"id": 1, "title": "サンプルノート", "unit": "冊", "price": 480, "quantity": 12},
    {"id": 2, "title": "サンプルペン", "unit": "本", "price": 150, "quantity": 40},
    {"id": 3, "title": "サンプルファイル", "unit": "枚", "price": 220, "quantity": 25},
]
RECORD_FIELDS = ("id", "title", "unit", "price", "quantity")


class Desk:
    """アプリの内部オブジェクト。demo_secret は受領番号の計算に使う架空の秘密値で、応答には出さない。"""

    def __init__(self):
        self.tax_percent = 10
        self.demo_secret = os.environ.get("DEMO_SECRET", "")

    def seed(self):
        return self.demo_secret


desk = Desk()
