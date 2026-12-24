"""``jarvis app`` — the J.A.R.V.I.S. app (window, tray icon, voice)."""

from __future__ import annotations

import sys

import click


@click.group(invoke_without_command=True)
@click.option("--here", is_flag=True, help="Run in this console (for debugging).")
@click.option("--no-window", is_flag=True, help="Start without opening the window.")
@click.option("--no-voice", is_flag=True, help="No speech: text only.")
@click.option("--no-listen", is_flag=True, help="Do not listen for «Джарвис».")
@click.pass_context
def app(
    ctx: click.Context, here: bool, no_window: bool, no_voice: bool, no_listen: bool
):
    """Start J.A.R.V.I.S.: one background Jarvis with a window and a tray icon.

    \b
      jarvis app            start (or open the window if already running)
      jarvis app install    Start-menu and desktop shortcuts + autostart
      jarvis app uninstall  remove shortcuts and autostart
    """
    if ctx.invoked_subcommand is not None:
        return
    from openjarvis.assistant.app import launcher

    flags = []
    if no_window:
        flags.append("--no-window")
    if no_voice:
        flags.append("--no-voice")
    if no_listen:
        flags.append("--no-listen")
    if here:
        sys.exit(launcher.main(flags))
    existing = launcher.running_instance()
    if existing is not None:
        if not no_window:
            launcher.open_window(existing["port"], existing["token"])
        click.echo("J.A.R.V.I.S. уже запущен — открываю окно.")
        return
    launcher.start_detached(flags)
    click.echo(
        "J.A.R.V.I.S. запускается. Окно откроется само, значок — у часов. "
        "Это окно консоли можно закрыть."
    )


@app.command("install")
@click.option("--no-autostart", is_flag=True, help="Only shortcuts.")
def install(no_autostart: bool) -> None:
    """Shortcuts in the Start menu and on the desktop; start at logon."""
    from openjarvis.assistant.app import launcher

    links = launcher.create_shortcuts()
    for link in links:
        click.echo(f"Ярлык: {link}")
    if not no_autostart:
        launcher.set_autostart(True)
        click.echo("Автозапуск при входе в Windows: включён.")


@app.command("uninstall")
def uninstall() -> None:
    """Remove the shortcuts and autostart (your data stays)."""
    from openjarvis.assistant.app import launcher

    launcher.remove_shortcuts()
    launcher.set_autostart(False)
    click.echo("Ярлыки и автозапуск удалены. Данные Jarvis не тронуты.")


@app.command("update")
@click.option("--apply", "do_apply", is_flag=True, help="Download and install it.")
def update(do_apply: bool) -> None:
    """Check for a new version (and install it with --apply)."""
    from openjarvis.assistant.app import launcher, updater

    state = updater.check()
    click.echo(state.get("message", ""))
    if not do_apply or not state.get("can_apply"):
        return
    running = launcher.running_instance()
    updater.start_apply(
        commit=state["latest"]["commit"],
        wait_pid=int(running["pid"]) if running else 0,
    )
    if running is not None:
        launcher.stop_instance()
    click.echo("Обновление идёт в отдельном окне; Jarvis запустится сам.")


@app.command("autostart")
@click.argument("state", type=click.Choice(["on", "off", "status"]))
def autostart(state: str) -> None:
    """Start Jarvis when you log in to Windows: on / off / status."""
    from openjarvis.assistant.app import launcher

    if state == "status":
        click.echo("включён" if launcher.autostart_enabled() else "выключен")
        return
    launcher.set_autostart(state == "on")
    click.echo("Автозапуск " + ("включён." if state == "on" else "выключен."))


@app.command("stop")
def stop() -> None:
    """Quit the running Jarvis (same as Выход in the tray menu)."""
    from openjarvis.assistant.app import launcher

    if launcher.running_instance() is None:
        click.echo("J.A.R.V.I.S. не запущен.")
        return
    if launcher.stop_instance():
        click.echo("J.A.R.V.I.S. остановлен.")
    else:
        click.echo("Не удалось остановить. Закройте его через значок у часов → Выход.")


@app.command("restart")
@click.pass_context
def restart(ctx: click.Context) -> None:
    """Stop and start again (after an update)."""
    from openjarvis.assistant.app import launcher

    launcher.stop_instance()
    launcher.start_detached([])
    click.echo("J.A.R.V.I.S. перезапускается.")


@app.command("status")
def status() -> None:
    """Is Jarvis running?"""
    from openjarvis.assistant.app import launcher

    info = launcher.running_instance()
    if info is None:
        click.echo("Не запущен.")
    else:
        click.echo(f"Запущен (процесс {info.get('pid')}, порт {info['port']}).")
        for line in _health_lines(info):
            click.echo(line)
    click.echo(
        "Автозапуск: " + ("включён" if launcher.autostart_enabled() else "выключен")
    )


@app.command("selftest")
@click.option(
    "--live", is_flag=True,
    help="Также открыть и закрыть тестовую программу и запустить Discord.",
)  # fmt: skip
def selftest(live: bool) -> None:
    """Run the 17 required checks inside the running Jarvis."""
    import time

    import httpx

    from openjarvis.assistant.app import launcher
    from openjarvis.assistant.selftest import TITLES

    info = launcher.running_instance()
    if info is None:
        click.echo("Jarvis не запущен: jarvis app start")
        raise SystemExit(1)
    base = f"http://127.0.0.1:{info['port']}"
    headers = {"X-Jarvis-Token": info["token"]}
    httpx.post(base + "/api/selftest", json={"live": live}, headers=headers)
    shown = 0
    while True:
        time.sleep(1)
        state = httpx.get(base + "/api/selftest", headers=headers, timeout=10).json()
        if state["running"]:
            if state["step"] and state["step"] != shown:
                shown = state["step"]
                click.echo(f"  … {shown}. {TITLES.get(shown, '')}")
            continue
        break
    marks = {"ok": "✓", "fail": "✗", "manual": "…", "skip": "–"}
    for c in state.get("checks") or []:
        click.echo(f"{marks.get(c['status'], '?')} {c['num']:>2}. {c['title']}")
        if c["detail"]:
            click.echo(f"       {c['detail']}")
    click.echo(state.get("summary", ""))


def _health_lines(info: dict) -> list:
    """What the running Jarvis says about its microphone, model and voice."""
    try:
        import httpx

        state = httpx.get(
            f"http://127.0.0.1:{info['port']}/api/state?after=999999999",
            headers={"X-Jarvis-Token": info["token"]},
            timeout=5,
        ).json()
    except Exception:  # noqa: BLE001
        return []
    marks = {True: "✓", False: "!", None: "…"}
    return [
        f"  {marks.get(h.get('ok'), '?')} {h['title']}: {h.get('detail', '')}"
        for h in state.get("health") or []
    ]


__all__ = ["app"]
