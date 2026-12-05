# Contributing to OmniChat

Thanks for helping. Bug reports, docs fixes, new providers and new styles are all welcome.

## Set up

```bash
git clone https://github.com/Sujay-Dynamisch/omnichat_ui.git
cd omnichat_ui
flutter pub get
cd example && flutter run   # uses DemoProvider, no API key needed
```

To try a real model, pass a key at run time (never commit it):

```bash
flutter run --dart-define=OPENAI_API_KEY=sk-...
```

## Before you open a pull request

```bash
dart format lib test example/lib
flutter analyze
flutter test
```

CI runs the same checks, plus a web build of the example and `flutter pub publish --dry-run`.

## Guidelines

- **Small, focused pull requests** are reviewed fastest. For a large change, open an issue first so we can agree on the approach.
- **Add a test** for bug fixes and new behavior. `test/smoke_test.dart` walks through every interaction and is a good place to add new flows.
- **Keep the API small.** Prefer a builder or a style field over a new top-level parameter.
- **Document public API** with `///` comments, and update the README and CHANGELOG when behavior changes.
- **No API keys** in code, tests or screenshots.

## Adding a provider

Extend `ChatProvider` in `lib/src/providers/builtin_providers.dart`, implement `streamReply`, and add a test that uses `MockClient` to check the request body and the parsed stream. See the OpenAI, Anthropic and Gemini tests in `test/omnichat_test.dart` for examples.

## Releasing (maintainers)

1. Bump `version` in `pubspec.yaml` and add a `CHANGELOG.md` entry.
2. Merge to `main`.
3. Tag and push: `git tag v0.2.0 && git push origin v0.2.0`. The publish workflow releases it to pub.dev.
