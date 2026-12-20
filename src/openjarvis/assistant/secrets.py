"""Secrets (OAuth tokens, API keys) in the operating system's credential store.

On Windows this is the Credential Manager, encrypted with the user's login
(DPAPI); on macOS the Keychain; on Linux the Secret Service. Nothing is ever
written to a plain file: if no secure backend is available, saving fails
with a clear error instead of falling back to plain text.

Windows limits one credential to about 1280 characters, so longer values are
split into numbered parts.
"""

from __future__ import annotations

import json
from typing import Any, Optional

SERVICE = "OpenJarvis"
_CHUNK = 900
_PARTS_PREFIX = "openjarvis-parts:"


class SecretStoreError(RuntimeError):
    pass


def _default_backend():
    try:
        import keyring
        from keyring.backends import fail
    except ImportError as exc:  # pragma: no cover - depends on install
        raise SecretStoreError(
            "Защищённое хранилище недоступно: установите пакет keyring "
            "(uv sync --extra assistant)."
        ) from exc
    backend = keyring.get_keyring()
    if isinstance(backend, fail.Keyring):  # pragma: no cover
        raise SecretStoreError("В системе нет защищённого хранилища паролей.")
    return keyring


class SecretStore:
    def __init__(self, backend: Any = None, service: str = SERVICE) -> None:
        self._backend = backend
        self._service = service

    @property
    def backend(self):
        if self._backend is None:
            self._backend = _default_backend()
        return self._backend

    def set(self, name: str, value: str) -> None:
        self.delete(name)
        if len(value) <= _CHUNK:
            self.backend.set_password(self._service, name, value)
            return
        parts = [value[i : i + _CHUNK] for i in range(0, len(value), _CHUNK)]
        for index, part in enumerate(parts):
            self.backend.set_password(self._service, f"{name}#{index}", part)
        self.backend.set_password(self._service, name, f"{_PARTS_PREFIX}{len(parts)}")

    def get(self, name: str) -> Optional[str]:
        value = self.backend.get_password(self._service, name)
        if value is None or not value.startswith(_PARTS_PREFIX):
            return value
        count = int(value[len(_PARTS_PREFIX) :])
        parts = []
        for index in range(count):
            part = self.backend.get_password(self._service, f"{name}#{index}")
            if part is None:
                return None
            parts.append(part)
        return "".join(parts)

    def delete(self, name: str) -> None:
        value = None
        try:
            value = self.backend.get_password(self._service, name)
        except Exception:  # noqa: BLE001
            pass
        if value is None:
            return
        if value.startswith(_PARTS_PREFIX):
            for index in range(int(value[len(_PARTS_PREFIX) :])):
                try:
                    self.backend.delete_password(self._service, f"{name}#{index}")
                except Exception:  # noqa: BLE001
                    pass
        try:
            self.backend.delete_password(self._service, name)
        except Exception:  # noqa: BLE001
            pass

    def set_json(self, name: str, value: Any) -> None:
        self.set(name, json.dumps(value, separators=(",", ":")))

    def get_json(self, name: str) -> Optional[Any]:
        raw = self.get(name)
        return json.loads(raw) if raw else None


__all__ = ["SecretStore", "SecretStoreError", "SERVICE"]
