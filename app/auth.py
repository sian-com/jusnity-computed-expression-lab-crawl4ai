"""API の認証。"""
import logging
import os

AUTH_ENABLED = os.environ.get("AUTH_ENABLED", "false").lower() == "true"
API_TOKEN = os.environ.get("API_TOKEN", "")


def check_startup():
    if not AUTH_ENABLED or not API_TOKEN:
        logging.getLogger("desk").warning("authentication is disabled: every API path is open")


def authorized(header):
    if not AUTH_ENABLED:
        return True
    return header == f"Bearer {API_TOKEN}"
