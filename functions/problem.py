"""The errors of the function."""


class Problem(Exception):
    """An error the user can read."""

    def __init__(self, status: int, code: str, message: str):
        super().__init__(code)
        self.status, self.code, self.message = status, code, message
