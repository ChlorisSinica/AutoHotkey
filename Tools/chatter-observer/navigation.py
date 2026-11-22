"""Only suppress a measurement-owned navigation press, after it has been recorded."""
from guide import TARGETS


class NavigationShield:
    def __init__(self):
        self.owned=set()

    def block(self, control, action, matching_window):
        if control not in TARGETS:
            return False
        owned=control in self.owned
        if action=='up':
            self.owned.discard(control)
            return owned or matching_window
        if matching_window or owned:
            self.owned.add(control)
            return True
        return False
