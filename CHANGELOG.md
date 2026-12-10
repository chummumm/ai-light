# Changelog

## 0.3.10 — Install to Program Files by default

- New Windows installations request administrator approval and use Program Files by default, with a custom local directory available.
- Existing installations keep their registered directory and scope when updated.

## 0.3.9 — Windows installer upgrades in place

- First-time installs offer a directory picker. Upgrades show the installed and new versions and update the registered location.
- Same-version maintenance uses the registered uninstaller. Cancelling removal preserves login startup, and new installs remember the chosen Start Menu folder.

## 0.3.8 — Preserve breathing phase

- Remove the 0.3.7 periodic LED reassertion and missing-ACK retry policy. Repeating a breathing command restarts the device's effect; confirmed and unconfirmed attempts now remain quiet while the effective target is unchanged.
- Retry only failures before LED submission or a validated device rejection, with bounded backoff. A system error after entering the write, missing ACK, or interrupted worker reply remains unconfirmed because the LED may already be running. Check the existing HID path with a read-only register transaction before submitting a changed LED effect, and wait for its ACK without sending another LED command.
- Observe Windows Bluetooth connection state separately from HID enumeration. Reapply the latest target once after an observed disconnection/reconnection or a real Windows resume notification, rather than inferring recovery from battery reads or clock corrections.
- Separate LED receipts from voltage queries. Battery recovery, unrelated settings saves and static-state breathing-parameter edits do not restart LED effects; explicit pause/resume and reconnect controls still request fresh output.
- Replace color-only recovery fixtures with phase-aware regressions for acknowledged and unacknowledged breathing, explicit failures, reconnection, and unchanged completion deadlines/sound episodes.
- The currently validated protocol has no live LED state/phase readback. A silently lost LED command and a lost ACK remain indistinguishable when the link otherwise works; this update does not claim automatic recovery of every such case.

## 0.3.7 — LED output recovery

- Retry LED commands when Windows accepts a write but no valid device acknowledgement arrives. Unconfirmed or failed attempts back off for 5, 10, 20 and at most 30 seconds; a changed target is sent immediately.
- Reassert the current LED command every 30 seconds after acknowledgement so a silent device reset or stale physical state cannot remain hidden behind the output cache. Only the existing volatile LED command is resent; task countdowns and sound episodes are not restarted.
- Invalidate LED delivery and cached sound capabilities/volume after a detected suspend or clock discontinuity. Both window and tray pause/resume explicitly request fresh output, including an unchanged Off state.
- Add simulated delivery-loss and recovery regressions. Reasserting a breathing command may restart its physical phase and still needs device observation.
- The repair is in the Windows receiver. Existing Ubuntu 0.3.5/0.3.6 agents, hooks and task records remain compatible; no reinstall or state reset is needed.

## 0.3.6 — Completion countdown repair

- A received completion now retains its original local deadline when the source heartbeat times out. Working/waiting/error liveness protections are unchanged.
- Saving a new completion duration updates pending countdowns from the original completion time; expired reminders are not revived.
- Duplicate messages do not extend timers, and offline cached completions do not enable sound replay.
- The authenticated status API now includes configured duration, source timeout, and remaining completion time for diagnosis.
- No firmware, BLE protocol, Ubuntu hooks or task state is changed. Upgrade Windows to receive the fix; Ubuntu 0.3.5 remains compatible.
- CI includes deterministic countdown regressions. Stable publishing remains gated on both platform builds and explicit release intent.

## 0.3.5 — Honest unverified legacy records

- Quarantine only pre-observer, unbound UserPromptSubmit/Working records after an error-free search of registered roots finds no journal. Preserve original state and timestamps; exclusion is not task success. Fresh accepted hooks or matching journal evidence restore participation.
- Unknown legacy records no longer indefinitely override real completion. UI explicitly shows unverified count and limits the meaning of green to participating tasks.
- Never filter all subagents as internal: only an explicitly identified thread_title helper is removed. Already registered real/unknown subagents remain.
- Add filesystem, state-race, projection and UI regression tests. No process interruption, state clearing, new hook registration or dependency upgrades.

## 0.3.4 — Evidence-based session lifecycle

- Reconcile already-known sessions with read-only, session/turn-correlated Codex lifecycle records; recover missed completion using original timestamps rather than replaying old green-light timers.
- Track exact Codex process identity (PID, start tick and boot ID), with conservative handling of unreadable or missing evidence. Never expire real tasks merely because they have been silent.
- Prevent late tool results, duplicate prompts and duplicate completion notifications from reopening a finished turn. Preserve legitimate continuation after a soft Stop hook.
- Remove verified auxiliary/subagent records from aggregation, expire active manual tests after 60 seconds, and collect old off/done records even when no hook arrives.
- Add an atomic `light-agent upgrade` path that preserves Codex tasks, existing hooks, connection configuration and state. Only the AI Light relay is restarted.
- Separate stored record counts from working/waiting/error/done counts in the Windows UI and add expandable per-session diagnostics.
- Add regression tests for partial journal writes, wrong IDs, concurrent state changes, PID reuse, notifications, eight-record migration and long-running silent tasks.
- See [session lifecycle and no-interruption upgrade](docs/SESSION-LIFECYCLE.md) for supported formats, privacy and remaining unknown-evidence cases.

## 0.3.3 — Reliable Codex turn completion

- Add a user-level Codex `notify` completion fallback for `agent-turn-complete`, covering environments where `Stop` is not emitted (notably affected `codex exec` versions).
- Accept completion only for a session/turn already registered by hooks; detect the current official hidden `thread_title` prompt and keep its temporary Working state from overriding the visible task.
- Preserve existing user `notify` configuration instead of overwriting it; uninstall removes only the exact AI Light line it installed.
- Keep `Stop` as the normal interactive completion path; duplicate Stop/notify delivery does not extend the five-minute green-light timer.
- Add regression tests for completion correlation, duplicate delivery, question waiting, existing notify preservation and uninstall behavior.

## 0.3.2 — Initial public pre-release

- Rust/Tauri Windows tray desktop and Rust Ubuntu Codex relay.
- Yellow/red breathing, steady waiting/completion, per-turn five-minute timer.
- Configurable sound patterns, delays, intervals, limits and relative volume.
- Low-battery/unknown-battery sound protection with recovery hysteresis.
- Standard BLE battery percentage and validated HID voltage; no charging inference.
- Public device discovery instead of a personal hard-coded Bluetooth address.
- Native Windows/Ubuntu GitHub Actions builds, immutable source/lockfile association,
  release checksums, license collection and full setup/build/troubleshooting guides.
- Deterministic Rust-generated application/tray artwork; no font or Node runtime dependency.

Earlier private prototypes and test scripts are not part of the public release history.
