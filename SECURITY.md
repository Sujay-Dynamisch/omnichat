# Security policy

## Supported versions

Security fixes are released for the latest minor version on pub.dev.

## Reporting a vulnerability

Please **do not** open a public issue. Use GitHub's private reporting instead: go to the **Security** tab of this repository and choose **Report a vulnerability**.

You can expect a first reply within 7 days. Once a fix is released, you'll be credited in the changelog unless you prefer otherwise.

## API keys

OmniChat never sends your API key anywhere except the provider URL you configure. Keys embedded in an app can still be extracted by anyone who has the app, so use the included [proxy](proxy/worker.js) in production.
