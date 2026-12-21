# Contributing to Radio Subtitles

Thanks for helping improve Radio Subtitles! Issues, ideas, translations and pull requests are welcome.

## Reporting bugs
- Open an **Issue** with your GTA VI build, VISE/VODKA version, what happened and how to reproduce it.
- Attach a screenshot or short clip if possible, plus the relevant lines of `plugins\radio_subtitles_asi.log` and your `plugins\radio_subtitles.ini` (remove any personal information first).

## Suggestions and translations
- Use **Issues** or **Discussions** for feature ideas and translation improvements.
- Language packs live in `mod_files/vise/plugins/lang/*.tsv` and are tab-separated: type, English source text, translated text. Keep the formatting and line endings intact.

## Pull requests
1. Fork the repository and create a branch from `main`.
2. Keep changes focused and explain what changed and why.
3. Test in game with GTA VI 1.0.2.1 through VODKA/VISE and say what you tested.
4. Use English for commit messages, code comments and documentation.
5. Do not upload game files, leaked assets, or content you do not have the right to share. Screenshots must be from your own game.
6. Leave version bumps, the release ZIP and the changelog to the maintainers unless asked.
7. If you used AI tools, say so in the pull request description and describe what was AI-generated or AI-assisted.

## Notes
- This public repository contains the release package: the Luau overlay, language packs, installer scripts, documentation and screenshots. The native C++ plugin source is kept in the maintainer's private development repository.
- Contributions are reviewed before being merged into `main`; be patient and keep discussion constructive.

## Code of conduct
Be respectful and helpful. Harassment, discrimination and sharing other people's work without permission are not accepted.
