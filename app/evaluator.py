"""文字列で受け取った式を評価する。計算フィールドと設定プレビューの両方から使う。"""
import ast

from desk import desk


def check_names(tree):
    # アンダースコアで始まる名前だけを拒否する
    for node in ast.walk(tree):
        name = node.attr if isinstance(node, ast.Attribute) else node.id if isinstance(node, ast.Name) else ""
        if name.startswith("_"):
            raise ValueError("name is not allowed")


def evaluate_text(text, names):
    tree = ast.parse(text.strip(), mode="eval")
    check_names(tree)
    # 式から税率（desk.tax_percent）を使えるように、内部のオブジェクトも渡している
    scope = {"desk": desk, **names}
    return eval(compile(tree, "<text>", "eval"), {"__builtins__": {}}, scope)
