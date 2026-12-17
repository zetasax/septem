<p align="center"><b>English</b> · <a href="README.it.md">Italiano</a></p>

<p align="center"><img src="docs/banner.png" alt="Septem — the notch app for IB students"></p>

<h3 align="center">Your MacBook's notch, finally useful.</h3>

<p align="center">
  Music from any app, your class timetable with a live countdown, ManageBac deadlines, a Pomodoro-style focus timer,<br>
  Claude and GitHub Actions status, all living in the notch. Free, light on battery, black &amp; white.<br>
  <b>Installs on school-managed Macs too: no admin password, nothing outside your user folder.</b>
</p>

<p align="center">
  <a href="https://github.com/zetasax/septem/releases/latest"><img src="https://img.shields.io/github/v/release/zetasax/septem?label=version&color=000000" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/price-free-000000" alt="Free">
  <img src="https://img.shields.io/badge/admin%20password-not%20needed-000000" alt="No admin password">
  <a href="https://github.com/zetasax/septem/stargazers"><img src="https://img.shields.io/github/stars/zetasax/septem?style=flat&color=000000" alt="Stars"></a>
</p>

<p align="center"><img src="docs/demo.gif" alt="Septem's notch: music, timetable, deadlines and your own colours" width="720"></p>

<p align="center">
  <a href="#install">Install</a> · <a href="#what-it-does">Features</a> · <a href="#modules">Modules</a> · <a href="https://septemib.it">Website</a> · <a href="https://www.instagram.com/septem.app/">Instagram</a>
</p>

> **If Septem makes your day a little easier, please ⭐ star the repo.** It's the only way other students find it.

---

## Install

Open **Terminal** (⌘ Space → "Terminal"), paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | bash
```

The Septem installer opens: pick **Student**, **Developer** or **Customise** and your two colours. In about a minute Septem builds itself, installs into *your* Applications folder (`~/Applications`) and launches. No password, no system settings touched.

> The first time, macOS may ask to install the *developer tools* (needed to build). Accept and run the line again.

Updates install themselves: a small prompt under the notch lets you choose **Update now** or **Later** (it then updates while you're away from the Mac).

> 🌍 Septem speaks **English and Italian**. Pick the language in the installer, or later in Septem › Settings › Language. Want another language? [Open an issue](https://github.com/zetasax/septem/issues) and help translate.

## What it does

| | |
|---|---|
| **♪ Music, any app** | Spotify, Apple Music, YouTube in Safari or Chrome, podcasts: cover art, controls and a live equaliser in the notch, on a widget and on the lock screen. Listening stats too. |
| **◷ Timetable** | Your current class and a countdown to the end of the lesson, right beside the camera. A heads-up 5 minutes before the next one. IB subjects with colours and icons ready to go. |
| **✓ ManageBac** | Paste your calendar link once: summatives, formatives and deadlines arrive by themselves, on the notch, the desktop and the lock screen. |
| **⏱ Focus** | 25 minutes of focus, 5 of break, a long break every 4 rounds. Time left sits on the sides of the notch; start it from any app with **⌃⌥F**. Minutes studied today and this week. |
| **📆 Exam countdown** | "IB exams in 127 days", whenever you're not in class. |
| **✳ Claude in the notch** | Knows when Claude is working (even in the cloud, **zero tokens**), shows steps and files touched, tells you when it's done or waiting for you. |
| **GitHub in the notch** | Recent repos, GitHub Actions status and notifications. The notch tells you when a build finishes. |
| **Workspaces** | A light browser with separate *School* and *Private* spaces, and a Pro mode with spaces, a command bar, split view and more. |
| **🎨 Your colours** | Black & white by default, or your own two colours across notch, widgets and windows. The notch itself always stays black, like the camera. |

<p align="center"><img src="docs/notch.png" alt="The notch closed, a heads-up and the notch open" width="900"></p>
<p align="center"><img src="docs/claude.png" alt="Claude in the notch" width="900"></p>

## Modules

Septem isn't one giant app. A small **Core** is always there and you add only what you need: the code of the other modules never even lands on your Mac, so the app stays tiny. While you choose, the installer shows how big the app will be and how much battery it will use.

| Module | Student | Developer |
|---|:-:|:-:|
| Core: music, stats, lock screen, battery, updates | ✓ | ✓ |
| Timetable & lessons, Tasks, Focus, ManageBac, School archive | ✓ | |
| Workspaces | ✓ | ✓ |
| Workspaces Pro, Claude, Septem MCP, GitHub | | ✓ |

Change modules and colours any time from **Settings › Customise**. Your data stays put when you remove a module.

## FAQ

**Is it safe?** All the code is here to read. Septem asks for no password, changes no system settings and installs nothing outside your user folder. It only checks GitHub for updates every 6 hours.

**Battery?** Septem sleeps until something happens: no constant polling. The installer shows the impact of each module before you install it.

**Windows?** The app is Mac-only (it needs the notch). The school archive works in any browser at [septemib.it](https://septemib.it).

**Can I contribute?** Yes, pull requests are welcome. Build with `bash build.sh` (only `swiftc`, no Xcode). Core lives in `Sources/`, each module in `Packs/<Name>/`; `bash scripts/check-packs.sh` checks every combination.

**Can I reuse the code?** Septem is free to use and the source is public, but it's not open source: you can't republish or sell it. See the [license](LICENSE).

---

<p align="center">
  <img src="docs/icon.png" width="64" alt=""><br>
  <b>Made by an IB student, for IB students.</b> If you like it, a ⭐ helps a lot.<br>
  <sub>© 2026 Septem · free for personal use · not affiliated with the International Baccalaureate Organization or Apple. Images are interface illustrations.</sub>
</p>
