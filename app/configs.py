"""設定プレビュー。受け取った指定から設定を作り、既定値を補った結果を返す。"""
from dataclasses import dataclass

from evaluator import evaluate_text


class InvalidConfig(Exception):
    """設定の指定が正しくない（HTTP 422）。"""


@dataclass
class FetchConfig:
    timeout_seconds: int = 10
    label: str = "sample-fetch"
    follow_redirects: bool = True


@dataclass
class RenderConfig:
    width: int = 1280
    height: int = 720
    format: str = "text"


CONFIG_NAMES = {"FetchConfig": FetchConfig, "RenderConfig": RenderConfig}


def preview(body):
    try:
        if "code" in body:
            made = evaluate_text(body["code"], CONFIG_NAMES)
        else:
            made = evaluate_text(f"{body['type']}()", CONFIG_NAMES)
            for key, value in body.get("params", {}).items():
                setattr(made, key, value)
    except Exception as exc:
        raise InvalidConfig("invalid_config") from exc
    if type(made) in CONFIG_NAMES.values():
        return {"type": type(made).__name__, "params": vars(made)}
    return {"type": "value", "params": {"value": made}}
