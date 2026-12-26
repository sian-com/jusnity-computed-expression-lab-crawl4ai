"""計算フィールド。各レコードに、計算した値の列を足して返す。"""
import logging
import re

import operations
from desk import RECORD_FIELDS, RECORDS
from evaluator import evaluate_text

log = logging.getLogger("desk")
NAME = re.compile(r"[a-z][a-z0-9_]{0,31}")


class BadRequest(Exception):
    """要求の形が正しくない（HTTP 422）。"""


def check_request(body):
    computed = body.get("computed")
    if not isinstance(computed, list) or not 1 <= len(computed) <= 20:
        raise BadRequest("computed_must_be_a_list")
    for field in computed:
        if not isinstance(field, dict):
            raise BadRequest("computed_field_must_be_an_object")
        name = field.get("name")
        if not isinstance(name, str) or not NAME.fullmatch(name) or name in RECORD_FIELDS:
            raise BadRequest("invalid_field_name")
        if "operation" not in field and "expression" not in field:
            raise BadRequest("operation_is_required")
    return computed


def compute_field(field, record):
    try:
        if "expression" in field:
            return evaluate_text(field["expression"], record)
        operation = field["operation"]
        function = getattr(operations, operation["op"])
        return function(*[record[name] for name in operation["fields"]])
    except Exception as exc:  # 計算できない値は default にして、ほかの列は返し続ける
        log.warning("computed field %s failed: %s", field["name"], type(exc).__name__)
        return field.get("default")


def extract(body):
    computed = check_request(body)
    return {"records": [{**r, **{f["name"]: compute_field(f, r) for f in computed}} for r in RECORDS]}
