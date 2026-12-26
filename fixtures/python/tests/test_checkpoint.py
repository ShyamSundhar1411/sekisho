import pytest

from sekisho_fixture import checkpoint


def test_papers_let_you_pass() -> None:
    assert checkpoint("Basho", papers=True) == "Basho may pass"


def test_no_papers_turns_you_back() -> None:
    assert checkpoint("Basho", papers=False) == "Basho is turned back"


def test_a_traveller_needs_a_name() -> None:
    with pytest.raises(ValueError):
        checkpoint("", papers=True)
