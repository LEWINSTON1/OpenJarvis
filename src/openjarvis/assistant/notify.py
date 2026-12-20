"""Windows desktop notifications (toasts) for reminders.

Uses the ``windows-toasts`` package (``--extra assistant``). On other systems
or without the package, :func:`toast` does nothing and returns ``False``.
"""

from __future__ import annotations

import logging
import sys

logger = logging.getLogger(__name__)

_toaster = None


def toast(title: str, text: str) -> bool:
    """Show a notification; never raises."""
    global _toaster
    if sys.platform != "win32":
        return False
    try:
        from windows_toasts import Toast, WindowsToaster

        if _toaster is None:
            _toaster = WindowsToaster("Jarvis")
        notification = Toast()
        notification.text_fields = [title, text]
        _toaster.show_toast(notification)
        return True
    except Exception:  # noqa: BLE001 - optional and best effort
        logger.debug("Toast failed", exc_info=True)
        return False


__all__ = ["toast"]
