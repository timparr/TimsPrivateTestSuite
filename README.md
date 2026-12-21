# TimsPrivateTestSuite

This separately installed addon provides in-game checks for library projects.
It is not part of the libraries it tests. Its source is public on GitHub; it is
not published on ESOUI.

The test panel opens at the top-left on login or UI reload, with cursor mode
enabled. Close it with the X and reopen it with `/tptest`. Minimise opens the
compact view; Max returns to the main panel without ending an active run. The
icon-picker action uses synthetic values and displays the confirmed selection
or cancellation; it does not save the selection.

At startup, setup ticks reflect ESO's enabled load states; gold labels mark
changes pending ReloadUI. ESO's state is not proof that addon code ran, and a
dependency-disabled addon may be checked in ESO's list but unticked here.
Click a checkbox or its label to change it. Selecting an addon ticks its listed
dependencies. Unticking it leaves its dependencies ticked; unticking a
required dependency also unticks selected addons that require it. Optional
dependents stay selected and can run without it.

ReloadUI applies the test setup and disables other addons, including unlisted
ones. The tester, Votan's Keybinder, libAddonKeybinds and selected addons'
required dependencies are included. Optional integrations are included when
selected automatically, unless a listed integration is subsequently unticked;
unlisted integrations remain automatic. LibTimsUtilities is not included just
because the tester is present. Select none clears the ticks, not mandatory
addons. Unavailable entries stay grey and toggleable but are ignored when
applying. Missing automatic optional integrations are reported before applying.
Choose a test target from the selector; it is independent of the setup
checkboxes and includes loaded addons from the My addons list. Opted-in addons
appear first, separated from the others. An eligible remembered target stays
selected when it is unloaded. If an older selection is outside My addons,
select an eligible target; the old saved selection is retained until then.
Loaded addons without the
`releaseSuite.testEntries` opt-in show `not enabled for testing`; malformed
providers show an error. Results and actions always belong only to the selected
target.

Start Review enables the selected addon's unit and guided tests. Restart Review
abandons the current report and starts a fresh one; Start New Review replaces a
completed report. Each declared guided-test list has its own button and status.
An in-progress report is adopted after a reload or target switch, and each
list resumes at its saved next step. Completed reports are read-only.

UI triggers appear separately under Utilities and can be used without starting
a review. Unit Tests replaces the addon's saved unit-suite result and reports
its result in the Tests section; the release suite also reports in chat.

Guided tests open the compact view. For visual checks, press Run and wait for
the green TEST OVER marker; the addon checks submitted content while you check
presentation. Run repeats the current check; Pass or Fail records your
observation, with optional feedback. If the panel reports `Rate limit hit`,
rerun after the limiter resets. UI-trigger questions ask for a manual
Pass/Fail; note any issues on a failure. The picker trigger uses synthetic
values and does not save the selected value.

A visible compact view returns to the full panel when the list finishes; a
closed panel stays closed. ReloadUI saves the latest report for inspection. An
interrupted run is not reported as a pass. ESO saves variables at reload/logout,
so a crash can leave an older report.

Finished asks for confirmation, enables Addon Selector and LibScrollableMenu,
reloads the UI and logs out. Configure an Addon Selector logout pack for the
current character first; that pack, not the previous selection, determines the
normal-play setup. If the logout pack or Addon Selector is unavailable, the
panel reports the problem and does not log out.

LibTimsUtilities is optional; if the remembered target is not loaded, the
panel reports that state and hides its test actions. An opted-in provider
missing a required API is reported as an error rather than treated as
unsupported.
Tim reported that Finished and the guided-test UI work in game.
