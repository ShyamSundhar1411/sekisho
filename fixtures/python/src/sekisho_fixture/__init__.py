"""A tiny package sekisho runs its Python checks against."""

__all__ = ["checkpoint"]


def checkpoint(traveller: str, papers: bool) -> str:
    """Let a traveller through the checkpoint only with papers."""
    if not traveller:
        raise ValueError("traveller needs a name")
    return f"{traveller} may pass" if papers else f"{traveller} is turned back"
