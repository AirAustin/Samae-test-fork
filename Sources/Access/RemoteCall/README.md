# Terminus RemoteCall demo sources

These files are vendored from the Terminus demo (`demo/app`) by 0xjohnny,
ecc521, forcequitOS, and the Terminus team. They are licensed under
GPL-3.0; the full Terminus license is in
[`../terminus/LICENSE.txt`](../terminus/LICENSE.txt).

Samae-specific additions:

- `remote_actions.h` and the action functions appended to
  `remotecall.m` / `remotecall/duo_milestone.m` expose the two SpringBoard
  actions used by the Terminus-only tool sections. Class names and selectors
  are resolved inside SpringBoard because `SBIconController` and `SBIconView`
  are not loaded in Samae.
- `TerminusTweaks.m` opens and closes a Terminus kernel session around each
  action, chooses the 39-bit legacy or 42-bit Duo engine from the live
  kernel's VA width, and clears the legacy session's SpringBoard exception
  action ports after restoring the thread.

The upstream demo and its overlay implementation are otherwise unchanged.
