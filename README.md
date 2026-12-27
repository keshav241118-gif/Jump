# Jump

A controller for your Mac desktop. Each round key takes you to one place: a website in the right Chrome profile, an app, a file or a folder. If the page is already open, Jump goes back to that tab instead of opening another.

![Jump's desktop widget](preview.png)

## What you need

- A Mac with Apple silicon and **macOS 27 or later**
- **Google Chrome** in your Applications folder, for website buttons
- **Touch ID**, only if you want to lock a button
- Apple's free Command Line Tools. If you don't have them, run this in Terminal and follow the window that opens:

```bash
xcode-select --install
```

## Install

Open Terminal and run these one at a time:

```bash
git clone https://github.com/keshav241118-gif/Jump.git
```

```bash
cd Jump
```

```bash
zsh build.sh install
```

Jump is built on your own Mac, put in the Applications folder inside your home folder, and started at every login. During the install, macOS may ask to let Terminal read data from other apps. Jump uses that once, to learn the names of your Chrome profiles.

Then right-click the desktop, choose **Edit Widgets**, find **Jump** and drag a size you like onto the desktop.

## Use

- **Click a key** to go there.
- **Press ⌥R** anywhere to open the Run bar. Type to find your buttons, open tabs, apps and websites, or press ⌘1 to ⌘9 for your first nine keys.
- **Add a button** with the + key. It takes the Chrome tab in front, or any app, file or folder.
- **Right-click a key in the Run bar** to edit, move, lock or remove it.

The first website button you click shows two switches to turn on:

| Permission | Why |
| --- | --- |
| Control Chrome | To see which tabs are open, and to open or select one |
| Accessibility | To pick the right Chrome profile and window |

## Locked buttons

A locked button opens only with a matching fingerprint. Its site is also covered in Chrome until you unlock it, and locks again when you leave it.

This keeps a page private from someone borrowing your Mac. It isn't a security barrier: it works only in Chrome and only while Jump is running.

## Privacy

Everything stays on your Mac. Jump has no account, no analytics and no server. Your buttons are in `~/Library/Application Support/Jump`.

## Update, change or remove

| To | Run this in the Jump folder |
| --- | --- |
| Update | `git pull`, then `zsh build.sh install` |
| Find Chrome profiles you added or renamed | `zsh build.sh profiles` |
| Run the tests | `zsh build.sh test` |
| Uninstall | `zsh build.sh uninstall` |

## If something doesn't work

- **A permission is on, but Jump still asks for it.** In System Settings, Privacy & Security, Accessibility, remove Jump with the – button, then click a key again.
- **macOS asks for permissions again after an update.** That's expected. Without a paid or self-made signing certificate, macOS treats each build as a new app. If you have a certificate, use `SIGN_WITH="its name" zsh build.sh install`.
- **The widget isn't in the list.** Log out and back in once.
- **A button opens in the wrong profile.** Run `zsh build.sh profiles`, then add the button again.

## Licence

[MIT](LICENSE). Not affiliated with any of the companies whose logos appear on the keys. Those names and logos belong to their owners.
