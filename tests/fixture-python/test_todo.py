import pytest

from todo import add


def test_add_appends_item():
    items = add([], "买牛奶")
    assert items == [{"text": "买牛奶", "done": False}]


def test_add_strips_whitespace():
    assert add([], "  写周报 ")[0]["text"] == "写周报"


def test_add_rejects_empty():
    with pytest.raises(ValueError):
        add([], "   ")
