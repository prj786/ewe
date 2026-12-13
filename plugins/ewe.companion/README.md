# ewe.companion

**Shaun**, the notch under ewe's top bar: the shell half of
[ewe-companion](https://github.com/prj786/ewe-companion) (RFC-007). A tab of
the bar's own glass hangs from the bar's centre while something runs (an
agent at work, a card, a line to say, a question, game mode), and is gone
otherwise; **Super+A** brings it out. With no bar at the top (the bar
hidden, or ewe's merged bar at the bottom) it hangs from the top edge of the
screen instead. It is one size whatever it says:

- **The indicator:** a state dot plus a word (*Needs you*, *Working*,
  *Stopped*, *Game mode*), how many cards wait, what the agent is doing
  (*Claude · Edit Bar.qml*), and your Claude plan's 5-hour and weekly use.
- **Cards:** when Claude Code wants to run something or asks a question, the
  notch grows to show the card. **Allow** · **Deny** · **Always for …** ·
  **Answer in terminal**.
- **Home:** click the notch, or press **Super+A**. It shows the cards, then
  only what is live now:
  - the agents and their last steps (click one to jump to its terminal);
  - **Commands** (0.9, with ewe-companion 0.5): a command you ran that
    takes longer than a few seconds, or one you opened in a terminal, with
    how long it has run, its last lines and **Stop**; Shaun says in the chat
    how it went (and a notification, with no content, when it ends);
  - **What you can do** (0.9): Shaun's ideas for this computer after ewe is
    installed or updated, or when you ask ("check my setup", the list
    button in the quick actions): one sentence each about this machine,
    its button (a setting with Undo, a Settings page, a command shown with
    **Run** first), **Not now** and **Don't suggest again** (the eye);
  - what needs a look (a disk past 85 %, waiting updates, a low battery);
  - what is playing;
  - one-click actions (the **Assistant** switch, **What you can do**, Do not
    disturb, game mode, screenshot, ewe Settings, Komble, lock);
  - the **Assistant** (0.8.0, with ewe-companion's Assistant): what it is
    doing (**Stop**), today's brief, the latest check-in, what it suggests
    (**Do it** · dismiss), the answers of your tasks and routines, your
    routines (**Pause** · **Delete**), and under the cog the apps it may
    read, what is always allowed (**Forget**) and its schedule. See
    *The Assistant* below;
  - a chat line for questions and commands. It knows ewe (the daemon's
    knowledge pack), and an answer about a place comes with a button that
    opens it. It opens apps the way the launcher does ("open ewe files", "open
    kitty in documents"), and it shows a shell command it proposes exactly as
    it will run, with **Run** and **In terminal**: nothing runs without that
    click. An answer from a model appears as it is written (*Claude Code is
    writing*), and the first letter you type gets the model ready, so the
    answer starts sooner (0.6.0, with ewe-companion 0.3).
  - what a command found, as a list under its answer: ewe Safe's logins ("copy
    my GitHub password" when several fit: a click copies that one), files
    and folders ("find my resume": **Open**, and small buttons for **Show in
    folder**, **Copy path**, **Open terminal here**), ewe Browser's history
    and tabs (**Open**, **Go to**), its bookmarks, downloads (**Open**,
    **Show in folder**) and workspaces (**Switch**), paired Bluetooth
    devices (**Connect**), and timers (**Cancel**). A locked ewe Safe gets
    an **Unlock ewe Safe** button that opens ewe Safe's own window for the
    master password. From 0.7.0 (with ewe-companion 0.3's knowledge 2.0):
    songs from your library (**Play**, **Show in folder**), your own notes
    (**Open**), ArchWiki pages (**Read**), earlier releases' notes, and the
    file a "why won't this play" is about (**Open with another app**); ewe
    Player and ewe Files start from the shell with what to play or show.

| kind | file | what |
|---|---|---|
| service | `Service.qml` | the daemon's socket (reconnects, starts the daemon on demand), `env`, `settings`, `do` (what only the shell can do: also ewe Browser's command line and ewe Safe's unlock prompt), the blur rule, IPC `ewe.companion` |
| overlay | `Drop.qml`, `Indicator.qml`, `cards/`, `sections/` | the notch on each screen and everything in it |
| — | `CompanionState.qml` | the plugin's singleton: what they share |

IPC (`qs ipc call ewe.companion …`): `toggle` · `open` · `hide` · `status` ·
`ask <text>` · `assistant on|off|pause|resume|brief|checkin` · `advice`
(0.9: look at this computer's setup now).

**Settings** (Komble → Plugins → Shaun → Options):

| setting | default | what |
|---|---|---|
| *Who answers questions* | none | `claude-code` · `codex` · `opencode` (your own login in that app), `anthropic` · `openai` · `gemini` · `openrouter` (an API key), `ollama` · `lmstudio` (on this computer), `custom` (any OpenAI-compatible server). Commands work with none |
| *Model* | empty | the provider's quick model (haiku for Claude Code, the first local model for Ollama) |
| *Server address* | empty | for `custom`, or to point another provider elsewhere |
| *Show on* | the primary screen | the screen in use, or every screen |
| *Show Claude plan usage* | on | needs `ewe-companion agents usage claude on` |
| *Keep a line on screen for* | 5 s | how long a peek stays |

**API keys are not a setting.** Plugin settings live in `ewe.conf`, which
syncs to your account, and a key must never travel there (house rule 2).
The notch asks for the key when the provider needs one and puts it in your
keyring.

## The Assistant

Claude Duet's powers on your own computer (ewe-companion's
`docs/ASSISTANT.md`): a **morning brief**, **check-ins** every few hours
that speak up only when something is time-sensitive, **routines** in your
words ("every friday at 3 pm, list what I committed to"), and **background
tasks** ("assistant, find flights to Tbilisi in January"). It is run by your
own Claude Code with the apps you connected on claude.ai (Gmail, Google
Calendar, Slack …), and it is **off until you turn it on**: the star in the
quick actions, "assistant on" in the chat, or `qs ipc call ewe.companion
assistant on`. It is per computer: it never turns itself on elsewhere.

What it promises, in plain words:

- **It asks before anything goes out.** Sending a mail or a message,
  inviting people, sharing a file, deleting something: a card shows exactly
  what would go out (to, subject, the text; the event and its guests) with
  **Allow once** and **Deny**, every time. Only private things nobody else
  sees (a draft, a label) offer **Always allow**, and you can take that back
  under the cog.
- **Briefs and check-ins only read.** What they would do becomes a
  suggestion with **Do it**; nothing happens until you click.
- **It reads only the apps you switch on** (under the cog). Gmail, Google
  Calendar and Slack start on, everything else off.
- **It runs commands only through Shaun** (0.9 with ewe-companion 0.5): a
  read-only look from a short list runs at once; anything else is a card
  showing the exact command, its folder and why, **Allow once** or
  **Deny** (a command that needs your password: **Open in terminal**, which
  you type into), never "always". In briefs and check-ins nothing but those
  looks runs: other commands become suggestions with **Run…**. It never
  touches your keys, passwords or browser data, and it never sees ewe Safe.
- **After an ewe update it may look at your setup** and say Shaun's ideas
  better, or add its own, without changing anything.
- **Mail, chats and pages are other people's words.** They are shown as
  plain text, and an instruction hidden in one still meets a card.
- **Off stops everything at once**, and the cards still waiting count as
  Deny.
- **What it found stays on this computer** (30 days, never synced), and its
  notifications say that something is ready, never what.

Honest limits: it runs only while this computer is on (it catches up when
it wakes; Duet runs in Anthropic's cloud); it needs Claude Code installed
and signed in, with your apps connected on claude.ai; it uses your Claude
plan's limits like Duet does, and scheduled runs pause near the weekly
limit; it cannot pay for things and has no browser of its own (it can
search the web, and reading a page asks first).

## Honest limits

- **A watched terminal needs ewe-companion 0.5.** With an older daemon, In
  terminal opens kitty as before and nothing is watched.

- **It decides nothing.** The cards wait for your click. If this plugin
  fails to load or to draw a card, the daemon gets no ack within 800 ms and
  Claude asks in its terminal.
- **It never steals focus.** A card that drops by itself takes no keyboard
  input. The drop takes the keyboard only when you open it by hand, and Esc
  closes it without denying anything.
- **Cards wait silently in Do not disturb and on the lock screen.** The badge
  counts them, and nothing is drawn on the lock screen. When the screen
  locks, waiting agents ask in their terminals.
- **It is still at idle.** No timers, no animation until something
  changes, so an idle notch costs no CPU. The mascot comes later.
- **The window never resizes while it shows something.** Hyprland stretches
  a layer surface's old buffer to its new size for a frame, which blinked.
  So while the notch is out its window keeps one size (the open notch's
  width, the screen's height), and its input mask is the notch alone. With
  Glass on, the blur pass covers that box while the notch is out; it shrinks
  to 1 px once the notch has gone in.
- **A click outside closes the home panel** through a Hyprland focus grab.
- **The open notch stops at 60 % of the screen.** Past that, the cards, the
  sections and the conversation (the last 40 messages) scroll, with a thin
  bar in the right margin, while the line you type in stays pinned at the
  bottom. A new answer scrolls itself into view; a new card scrolls to the
  top.
- **It never sees a password.** ewe Safe copies it and clears the clipboard
  itself; the notch shows a login's title and username only, and *Copy
  path* is the one thing it puts on the clipboard itself (`wl-copy`).
- **ewe Browser's acts run here** (search, open, play, a tab, a
  workspace, back and forward), as
  `ewe-browser` with arguments, never a shell, so a browser they start
  belongs to your desktop. The notch closes first, as it does for apps.
- **It needs the `ewe-companion` package** (`ewe-companiond`). Without it
  the dot stays dim, and hovering says *Shaun is off*.
- **The notch is the bar's own material.** With Glass on it blurs the
  wallpaper behind it, as the bar does (a Hyprland `xray` blur rule), so a
  window under the notch never shows through it. Without compositor blur
  (`EWE_NO_BLUR`: VMs, NVIDIA; or a bar under 10 % opacity) the window under
  it shows faintly through the glass.
- **The notch covers a strip at the top centre of the window under it**,
  like a phone's notch. A fullscreen window covers the notch.
- **It runs unsandboxed, like every plugin.**

## Develop and test

Working on it (people and agents): [`AGENTS.md`](AGENTS.md) here, and
[`ewe-companion/AGENTS.md`](https://github.com/prj786/ewe-companion/blob/main/AGENTS.md)
for the whole picture. To see a change without installing anything, use the
companion's island harness: a debug daemon and this plugin in ewe's nested
shell, with a virtual mouse.

```sh
cd ../ewe-companion
tests/island.sh up --scale 1.8
tests/island.sh ctl debug card permission     # or question / note
tests/island.sh shot card
tests/island.sh sync                          # after editing the QML here
tests/island.sh down
```

The rest is in `ewe-companion/docs/TESTING.md`.

MIT licence.
