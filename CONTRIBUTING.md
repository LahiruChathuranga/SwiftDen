# Contributing to SwiftPane

Thank you for your interest in contributing to **SwiftPane**! Whether you're fixing a bug, adding a feature, improving documentation, or reporting an issue, your help is welcome.

## Reporting Issues

Before opening a new issue, please search [existing issues](https://github.com/LahiruChathuranga/SwiftPane/issues) to see if it has already been reported.

- **Bug Reports**: Use the [Bug Report template](https://github.com/LahiruChathuranga/SwiftPane/issues/new?template=bug_report.md) and include:
  - macOS version and Apple Silicon / Intel architecture
  - Xcode / Swift version (`swift --version`)
  - Clear steps to reproduce the issue
  - Screenshots or console output if applicable
- **Feature Requests**: Use the [Feature Request template](https://github.com/LahiruChathuranga/SwiftPane/issues/new?template=feature_request.md) to describe the problem you're solving and your proposed solution.

## Creating a Pull Request

1. **Fork & Clone** the repository:
   ```zsh
   git clone https://github.com/<your-username>/SwiftPane.git
   cd SwiftPane
   ```
2. **Create a feature branch** from `main`:
   ```zsh
   git checkout -b feat/your-feature-name
   ```
   *(Use `fix/...` for bug fixes or `docs/...` for documentation updates.)*
3. **Make your changes** and follow the existing Swift 6 / SwiftUI conventions in `Sources/SwiftPaneCore`.
4. **Run the test suite** and make sure all tests pass:
   ```zsh
   swift test
   ```
5. **Verify the app builds cleanly** (optional for doc-only changes):
   ```zsh
   zsh Scripts/package_app.sh
   ```
6. **Commit & Push** your branch:
   ```zsh
   git add .
   git commit -m "Describe your change concisely"
   git push origin feat/your-feature-name
   ```
7. **Open a Pull Request** against `LahiruChathuranga/SwiftPane` (`main` branch):
   - Fill out the PR template clearly.
   - Link any related issue (e.g. `Closes #12`).
   - Attach before/after screenshots or a short screen recording for UI changes.

## Project Structure

- `Sources/SwiftPaneApp/` — macOS app entrypoint, menu commands, and window configuration
- `Sources/SwiftPaneCore/Models/` — Notebooks, templates, and `WorkspaceStore` state/persistence
- `Sources/SwiftPaneCore/Services/` — Swift execution engine, live typechecker, formatter, stdout capture, package resolver, and update checker
- `Sources/SwiftPaneCore/Views/` — Liquid Glass workspace, AppKit code editor, live preview stage, command palette, sidebar, and console drawer
- `Tests/SwiftPaneTests/` — Swift Testing unit & integration test suite
- `Scripts/` — `.app` bundler and styled `.dmg` installer scripts

## Code of Conduct

Be respectful, constructive, and welcoming in issues, discussions, and code reviews.
