<p align="center"><img src="profile/img/garage.jpg" width="100%" alt="Ampersand Labs. Three people in red, green and blue hoodies and welding masks build a giant red ampersand in a garage."></p>

What every Ampersand Labs repo shares. You're probably looking for [our front page](https://github.com/LabsAmpersand), which lives in [profile/README.md](profile/README.md).

This is a work in progress, like everything else here.

## The checks

[checks.yml](.github/workflows/checks.yml) looks at what is in a repo and runs what fits:

| Always | When the repo has it |
| --- | --- |
| Leaked passwords and keys, in every commit | Node: lint, types, build, tests |
| Packages with serious known holes | Python: broken code, tests |
| Unfinished merges, broken shell scripts, unsafe workflows | Rust: build, tests |
| | Flutter: errors, tests |
| | Java and Android: build, tests |
| | C and assembly with a Makefile: build |

Unity projects only get the first column, because building one needs a Unity licence.

## A new repo

```sh
git clone https://github.com/LabsAmpersand/.github && .github/scripts/protect.sh my-new-app
```

That turns on GitHub's security features and opens a pull request with the checks. Without a terminal: in the new repo, open **Actions**, then **New workflow**, and pick **Ampersand Labs checks**.

## If a check goes red

- **Leaked key:** make a new key and switch the old one off first. Deleting the file leaves it in the history. If it's a false alarm, put the fingerprint from the log in a file called `.gitleaksignore`.
- **Dangerous package:** update it. Dependabot has often opened a pull request for it already.
- **A build that can't run on Ubuntu:** see the note at the top of the repo's `checks.yml`.
