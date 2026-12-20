"""Tests for the model-assisted command interpreter."""

from __future__ import annotations

from openjarvis.assistant.interpreter import CommandInterpreter, looks_like_action


def _fixed(reply: str):
    calls = []

    def generate(system: str, user: str) -> str:
        calls.append(user)
        return reply

    return generate, calls


def test_free_phrasing_becomes_a_canonical_command():
    gen, _ = _fixed("громче на 10")
    assert CommandInterpreter(gen).interpret("сделай чтоб было погромче") == (
        "громче на 10"
    )


def test_model_answer_is_cleaned():
    gen, _ = _fixed("Команда: «открой яндекс музыку».\nПояснение: ...")
    assert CommandInterpreter(gen).interpret("врубай музон") == "открой яндекс музыку"


def test_none_answer_is_ignored():
    gen, _ = _fixed("НЕТ")
    assert CommandInterpreter(gen).interpret("включи мозги, расскажи шутку") is None


def test_answer_that_is_not_a_command_is_rejected():
    gen, _ = _fixed("Я не могу управлять компьютером")
    assert CommandInterpreter(gen).interpret("сделай погромче") is None


def test_plain_questions_skip_the_model():
    gen, calls = _fixed("громкость 50")
    assert CommandInterpreter(gen).interpret("как дела?") is None
    assert CommandInterpreter(gen).interpret("расскажи про чёрные дыры") is None
    assert calls == []


def test_model_errors_do_not_break_chat():
    def boom(system: str, user: str) -> str:
        raise RuntimeError("ollama down")

    assert CommandInterpreter(boom).interpret("врубай музон") is None


def test_looks_like_action():
    assert looks_like_action("Джарвис, врубай музон")
    assert looks_like_action("хочу поиграть в кс")
    assert not looks_like_action("сколько будет два плюс два")
    assert not looks_like_action(" ".join(["открой"] * 25))
