# Contributing to Mytikas

Report a bug using the bug report form on the repository’s Issues tab. Include the addon version (`/mytikas version`) and the WoW build from the login screen.

## Check a change

Fork the repository, clone your fork and add the organization repository as `upstream`. On Ubuntu 24.04 x86-64, install the tools once outside the checkout.

```sh
sudo apt-get update
sudo apt-get install git lua5.1 liblua5.1-0-dev luarocks python3-venv build-essential curl
./scripts/install-qa-tools.sh "$HOME/.local/mytikas-qa"
```

Use Python 3.10 or later. Commit your changes and run the following from the clean repository root, even for documentation edits. Replace `upstream` with `origin` for a direct organization clone.

```sh
export PATH="$HOME/.local/mytikas-qa/bin:$PATH"
git fetch upstream main
git merge upstream/main
./scripts/qa.sh upstream/main HEAD
```

The six jobs cover static analysis, Lua and Python tests, compatibility and translations, [baseline replay](docs/engineering/parity.md), [packaging](docs/engineering/package.md) and fault injection. Publishing tests use fixtures. No release credentials are needed. For a shorter feedback loop, `./scripts/check.sh` runs syntax, behavior and archive checks.

Every PR into `main` needs **Mytikas PR QA** from GitHub Actions on up-to-date code. Resolve review threads. Human approvals are optional. Push checks have different names. After a new upstream merge, update your branch and let the PR jobs rerun.

## Try the addon in Forever

Exit WoW and back up your existing `_forever_/Interface/AddOns/Mytikas` folder. Copy the checkout’s inner `Mytikas` folder into `_forever_/Interface/AddOns`. The TOC should sit directly inside the installed addon folder. Keep the `WTF` directory in place to exercise the upgrade with your saved settings. Enable Mytikas at character selection, enter the world, open the window with `/mytikas` and exercise the changed command or control. Restore your backup after testing.

Keep Lua readable. Blizzard requires visible addon code and prohibits excessive chat use. In this addon a player click, key press or slash command starts a recruitment post. Echo handlers and timers only observe delivery. [Blizzard UI Add-On Development Policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534/1)

Open a pull request with the player-visible change and your verification results. Maintainers use the first answer to prepare release notes.

Follow [agent guidance](AGENTS.md) and report untested client paths alongside check results.
