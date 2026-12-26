# Releasing

The tag is the version. A tag `v0.4.0` is a release for everyone. A tag with a suffix, such as `v0.4.0-beta.1` or
`v0.4.0-rc.1`, is a pre-release: only people who turned on "Include pre-releases" are offered it.

    make release VERSION=v0.4.0
    make release-pre VERSION=v0.4.0-beta.1

Each puts the tag on GitHub's `main`, whatever is checked out here, and pushes it. It needs only `git push`. The
[Release workflow](https://github.com/coreyhulen/tabtop/actions/workflows/release.yml) then:

1. checks that the tag is on `main`,
2. runs the tests, and at the same time builds for Apple silicon and Intel, signs, and has Apple notarize it,
3. publishes the release with `Tabtop.zip` and notes made from the pull requests. A release's notes start at the release
   before it, so they include what was in its pre-releases.

Nothing is published if a step fails, but the tag stays. If the cause was outside the code, run the failed jobs again in
the workflow. Otherwise fix it on `main` and use the next version.

Pre-releases are ordered by their word, then their number: `alpha.2`, `beta.1`, `beta.10`, `rc.1`, and then the release.

A build made here takes its version from the newest tag before it, or 0.0.0 if there is none.

The download button, Homebrew and the install script all take `Tabtop.zip` from the latest release, so a release needs no
change to them. Homebrew reads `Casks/tabtop.rb` from `main`.

## Set up once

The certificate and the key belong to team 285A9XA3DF. They are secrets of a GitHub environment, not of the repository, so
that only this workflow on `main` or a version tag can read them.

1. In Xcode > Settings > Accounts, pick the team, then Manage Certificates, +, Developer ID Application.
2. In Keychain Access > login > My Certificates, export that certificate as `certificate.p12` with a password.
3. In App Store Connect > Users and Access > Integrations > App Store Connect API, make a team key with the Developer role.
   Note the Key ID and the Issuer ID, and download the `.p8` file, which works only once. A key that this team already has
   for another project works too.
4. In the repository's Settings > Environments, make one named `release`. Under Deployment branches and tags, choose
   Selected branches and tags, and add the branch `main` and the tag `v*`.
5. Add these secrets to it:

| Secret | Value |
| --- | --- |
| `APPLE_CERT_B64` | What `base64 -i certificate.p12 \| pbcopy` copies |
| `APPLE_CERT_PASSWORD` | The password from step 2 |
| `APPLE_ASC_KEY_ID` | The Key ID |
| `APPLE_ASC_ISSUER_ID` | The Issuer ID |
| `APPLE_ASC_KEY_P8` | The whole text of the `.p8` file |

6. Delete `certificate.p12`.
