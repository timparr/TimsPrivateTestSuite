# TimsPrivateTestSuite

This separately installed addon provides in-game checks for library projects.
It is not part of the libraries it tests. Its source is public on GitHub; it is
not published on ESOUI.

The test panel opens at the top-left on login or UI reload, with cursor mode
enabled. Close it with the X and reopen it with `/tptest`. Minimise opens the
compact view; Max returns to the main panel without ending an active run. The
icon-picker action uses synthetic values and displays the confirmed selection
or cancellation; it does not save the selection.

Select addons with the remembered checkboxes and use ReloadUI to apply the
test setup. This disables other addons, includes the tester, Votan's Keybinder,
libAddonKeybinds and selected addons' required dependencies, and includes the
optional integrations of selected MAS addons. The tester also includes
LibTimsUtilities. Select none clears the ticks, not the mandatory addons.
Unavailable entries stay grey and toggleable; their ticks are remembered but
ignored. Missing automatic optional integrations are reported before applying.
Library test actions appear whenever LibTimsUtilities is loaded, regardless
of the enabled addon selection.

Unit Tests replaces the library's saved release-test report and shows the
result or an error. The release suite also reports its results in chat.

Guided Tests replaces its latest report and opens the compact view. For visual
checks, press Run and wait for the green TEST OVER marker; the tester checks
submitted content while you check presentation. Run repeats the current check;
Pass or Fail records your observation, with optional feedback. If the panel
reports `Rate limit hit`, rerun after the limiter resets.

The picker question asks for a manual Pass/Fail; note any issues on a failure.
It does not open or operate the picker. A visible compact view returns to the
full panel when the run finishes; a closed panel stays closed. ReloadUI saves
the latest report for inspection. An interrupted run is not reported as a
pass. ESO saves variables at reload/logout, so a crash can leave an older report.

Finished asks for confirmation, enables Addon Selector and LibScrollableMenu,
reloads the UI and logs out. Configure an Addon Selector logout pack for the
current character first; that pack, not the previous selection, determines the
normal-play setup. If the logout pack or Addon Selector is unavailable, the
panel reports the problem and does not log out.

LibTimsUtilities is optional; when it is not loaded, the panel opens without
warning and hides its library test actions. If the library is loaded but an
action's required API is unavailable, that action is disabled.
Tim reported that Finished and the guided-test UI work in game.
