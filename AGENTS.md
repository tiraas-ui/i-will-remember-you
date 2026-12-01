# Repository workflow

- Use https://github.com/tiraas-ui/i-will-remember-you as the project repository. Use the connected GitHub account `tiraas-ui`. Prefer the connected GitHub tools for repository work.
- Plan each requested new feature in a GitHub issue labelled `new feature` before implementation. Record the problem, proposed behavior and scope, acceptance criteria, and relevant tests or manual validation. Use the New feature issue template; do not invent future feature plans.
- Commit and push every completed, authorized change, including documentation and workflow changes. The user has authorized routine commits and pushes; do not leave completed work only in local files or repeatedly request permission. Use clear commit messages and reference the relevant issue when applicable.
- Run checks appropriate to the change before committing. Report the validation outcome and commit or repository link when the work is complete.
- Put distributable addon ZIPs in GitHub Releases as assets for the matching addon version, with release notes describing the actual changes. Do not commit release ZIPs to the source tree. Keep private player names, guild identities, invite codes, and saved data out of public release assets and previews.
- Package from an explicit runtime file list (TOC, its Lua files, required Media textures, and README), never the entire working folder. Exclude Git metadata, local previews, backups, tests, and saved data. Inspect archive contents and verify the version before uploading.
