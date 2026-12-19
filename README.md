# TimsPrivateTestSuite

This private, separately installed addon provides in-game checks for library
projects. It is not part of the libraries it tests.

The test panel opens on login or UI reload. Close it with the X and reopen it
with `/tptest`. The icon-picker action uses synthetic values and displays the
confirmed selection or cancellation; it does not save the selection.

LibTimsUtilities is optional so the panel still appears when it is unavailable.
The picker action is disabled unless the required picker API is present.
Actual in-game behavior has not yet been verified.
