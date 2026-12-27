# macpermit

`macpermit` is a command-line tool whose first reader is an AI agent. It turns the Accessibility and Screen Recording permissions of a Mac on and off for one app its owner names, by pressing the buttons of System Settings through [Cua Driver](https://github.com/trycua/cua), and reads each before and after.

## Install

On macOS arm64:

```sh
brew install sunfmin/tap/macpermit
```

For an AI agent, the skill that points at the tool's help:

```sh
npx skills add sunfmin/macpermit
```

`macpermit` presses the buttons of System Settings through Cua Driver, which is installed apart, from [its repository](https://github.com/trycua/cua). `macpermit doctor` says what is still missing on a machine.

## Use

`macpermit --help` is the manual, and its only copy: it lists every command, and `macpermit <command> --help` says what one reads, writes and answers. Every command answers in words on stdout, and with `--json` in one JSON object, for a program; `macpermit doctor` says whether this machine can run it.

An agent that works with the tool is sent to its help by [the skill](skills/macpermit/SKILL.md).

## Develop

Read `tide-cli help all` for build instructions. The director coordinates work with `ringmaster` in one directory on `main`. When a change needs a mutant record, the director uses `ringmaster start` to have a second agent pick from the output of `slimfit check --mutants`.

After everyone commits, the director runs `./gate.sh` once. If it passes, the director pushes the default branch `main` directly. Track remaining work in GitHub issues.

Only when the owner asks for a release, run `sendoff plan macpermit`. Review the commits, versions, order and any refusals, then run `sendoff run <plan id>`.

## License

[MIT](LICENSE).
