"""``jarvis assistant`` — run commands, inspect apps, aliases and the action log."""

from __future__ import annotations

from typing import Optional

import click
from rich.console import Console
from rich.markup import escape
from rich.table import Table


def _router(confirm_with_prompt: bool = True):
    from openjarvis.assistant.db import AssistantDB
    from openjarvis.assistant.router import CommandRouter
    from openjarvis.core.config import load_config

    config = load_config()
    db = AssistantDB(getattr(config.assistant, "db_path", "") or None)

    def ask(question: str) -> Optional[str]:
        return click.prompt(question, default="", show_default=False)

    return CommandRouter(db, confirm=ask if confirm_with_prompt else None, source="cli")


@click.group()
def assistant() -> None:
    """Personal assistant: commands, programs, aliases, action log."""


@assistant.command("do")
@click.argument("text", nargs=-1, required=True)
def do_cmd(text: tuple[str, ...]) -> None:
    """Run a spoken-style command, e.g.: jarvis assistant do открой стим"""
    router = _router()
    try:
        from openjarvis.assistant.pipeline import handle_utterance

        reply = handle_utterance(router, " ".join(text))
    finally:
        router.db.close()
    if reply is None:
        click.echo("Это не команда — такие фразы отвечает модель в jarvis chat.")
        raise SystemExit(1)
    click.echo(reply)


@assistant.command("apps")
@click.option("--refresh", is_flag=True, help="Rescan installed programs and games.")
@click.option("--games", "only_games", is_flag=True, help="Show games only.")
def apps_cmd(refresh: bool, only_games: bool) -> None:
    """List the programs and games Jarvis can open."""
    router = _router(False)
    try:
        if refresh:
            click.echo(f"Found: {router.registry.refresh()}")
        records = router.registry.all("game" if only_games else None)
    finally:
        router.db.close()
    table = Table("Name", "Kind", "Source", "Launch target")
    for r in records:
        table.add_row(escape(r.name), r.kind, r.source, escape(r.target))
    Console().print(table)


@assistant.group("alias")
def alias_group() -> None:
    """Your own names for programs ("кска" → Counter-Strike 2)."""


@alias_group.command("add")
@click.argument("alias")
@click.argument("program")
def alias_add(alias: str, program: str) -> None:
    router = _router(False)
    try:
        record = router.registry.add_alias(alias, program)
    finally:
        router.db.close()
    if record is None:
        raise click.ClickException(f"Program not found: {program}")
    click.echo(f"{alias} → {record.name}")


@alias_group.command("remove")
@click.argument("alias")
def alias_remove(alias: str) -> None:
    router = _router(False)
    try:
        removed = router.registry.remove_alias(alias)
    finally:
        router.db.close()
    click.echo("Removed." if removed else "No such alias.")


@alias_group.command("list")
def alias_list() -> None:
    router = _router(False)
    try:
        aliases = router.registry.aliases()
    finally:
        router.db.close()
    for alias, name in sorted(aliases.items()):
        click.echo(f"{alias} → {name}")


@assistant.command("log")
@click.option("-n", "limit", default=20, show_default=True)
def log_cmd(limit: int) -> None:
    """Show the action log (every command, confirmation and result)."""
    router = _router(False)
    try:
        rows = router.db.recent_actions(limit)
    finally:
        router.db.close()
    table = Table("Time (UTC)", "Action", "Level", "Decision", "OK", "Result")
    for r in reversed(rows):
        table.add_row(
            r["ts"],
            r["action"],
            r["level"],
            r["decision"],
            "yes" if r["success"] else "no",
            escape(r["result"]),
        )
    Console().print(table)


@assistant.command("permissions")
@click.option("--reset", is_flag=True, help="Forget every 'always' answer.")
def permissions_cmd(reset: bool) -> None:
    """Show or reset the actions you allowed with 'всегда'."""
    router = _router(False)
    try:
        if reset:
            router.db.clear_grants()
            click.echo("All remembered permissions were reset.")
            return
        rows = router.db.query("SELECT * FROM permission_grants ORDER BY action")
    finally:
        router.db.close()
    for r in rows:
        click.echo(f"{r['action']} [{r['target']}] = {r['decision']}")
    if not rows:
        click.echo("No remembered permissions.")


__all__ = ["assistant"]
