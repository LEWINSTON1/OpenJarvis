"""The J.A.R.V.I.S. app: one background process with a window and a tray icon.

- :mod:`.core` — the brain: commands, the language model, speech, reminders,
  mail, Telegram, activity; every turn goes through one worker thread;
- :mod:`.wake` — always listening for «Джарвис» (and «стоп» while talking);
- :mod:`.activity` — what is in front of the user, games, idle time, breaks;
- :mod:`.server` — the local web API and page shown in the app window;
- :mod:`.launcher` — the window, the tray icon, shortcuts and autostart.

Start with ``jarvis app``.
"""
