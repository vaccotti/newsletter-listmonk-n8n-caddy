#!/usr/bin/env python3
"""Revisa que el repositorio no meta dominios, correos ni secretos reales.

Permite example.com, example.org y example.net, las direcciones de
documentacion de los RFC 5737 y 127.0.0.1 / 0.0.0.0, y los sitios de la
documentacion oficial que el README cita.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
IPV4 = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")
URL = re.compile(r"https?://[^\s)\]>'\"`]+")
SECRET = re.compile(
    r"AKIA[0-9A-Z]{16}|BEGIN (?:RSA |OPENSSH |EC )?PRIVATE KEY|"
    r"ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[baprs]-|sk_live_[0-9A-Za-z]{10,}"
)
LONG_DASH = re.compile("[\u2013\u2014]")

EMAIL_SUFFIXES = ("@example.com", "@example.org", "@example.net")
DOC_HOSTS = {
    "listmonk.app",
    "docs.n8n.io",
    "n8n.io",
    "caddyserver.com",
    "hub.docker.com",
    "docs.docker.com",
    "github.com",
}
SKIP_DIRS = {".git", "backups"}


def host_ok(host: str) -> bool:
    host = host.lower().split(":")[0].rstrip(".")
    if host in {"localhost", "127.0.0.1"}:
        return True
    # Nombres de un solo tramo: red interna de Docker (listmonk, n8n) o un
    # placeholder del compose, como ${N8N_DOMAIN}. Un dominio publico lleva punto.
    if "." not in host:
        return True
    if IPV4.fullmatch(host) and ip_ok(host):
        return True
    for base in ("example.com", "example.org", "example.net"):
        if host == base or host.endswith("." + base):
            return True
    return host in DOC_HOSTS


def ip_ok(ip: str) -> bool:
    parts = ip.split(".")
    nums = []
    for part in parts:
        if not part.isdigit():
            return True
        number = int(part)
        if number > 255:
            return True
        nums.append(number)
    if ip in {"0.0.0.0", "127.0.0.1"}:
        return True
    a, b, c = nums[0], nums[1], nums[2]
    if (a, b, c) == (203, 0, 113):
        return True
    if (a, b, c) == (192, 0, 2):
        return True
    if (a, b, c) == (198, 51, 100):
        return True
    return False


def files():
    for path in ROOT.rglob("*"):
        if not path.is_file():
            continue
        if any(part in SKIP_DIRS for part in path.parts):
            continue
        yield path


def main() -> int:
    problems: list[str] = []
    for path in files():
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            problems.append(f"{path}: no es texto UTF-8")
            continue
        rel = path.relative_to(ROOT)
        for match in LONG_DASH.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            problems.append(f"{rel}:{line}: raya larga")
        for match in SECRET.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            problems.append(f"{rel}:{line}: posible secreto")
        for match in EMAIL.finditer(text):
            email = match.group(0).lower()
            if not email.endswith(EMAIL_SUFFIXES):
                line = text.count("\n", 0, match.start()) + 1
                problems.append(f"{rel}:{line}: correo no permitido ({email})")
        for match in IPV4.finditer(text):
            ip = match.group(0)
            if not ip_ok(ip):
                line = text.count("\n", 0, match.start()) + 1
                problems.append(f"{rel}:{line}: IP no permitida ({ip})")
        for match in URL.finditer(text):
            raw = match.group(0).rstrip(".,);")
            host = raw.split("://", 1)[1].split("/")[0]
            if not host_ok(host):
                line = text.count("\n", 0, match.start()) + 1
                problems.append(f"{rel}:{line}: dominio no permitido ({host})")

    if problems:
        print("Hay datos que no deberian estar en la plantilla:", file=sys.stderr)
        for problem in problems:
            print(problem, file=sys.stderr)
        return 1
    print("Sin dominios, correos ni secretos fuera de los ejemplos.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
