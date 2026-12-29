# Contributing

For bug reports, include your macOS version, the steps to reproduce the issue and an invented example. Leave out API keys and private text.

## Run the tests

Install Xcode 16.3 or newer, XcodeGen and Python 3. Tests use a local server and need no API key.

```sh
xcodegen
xcodebuild -scheme CheckItGrammatically -destination 'platform=macOS' test
```

Edit project settings in `project.yml`. For interface changes, check both light and dark mode.
