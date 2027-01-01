# Passaround

A sign-up sheet for your talk. At the end, show a QR code. People scan it, leave their email, and you send them the slides and materials afterward. Each talk gets its own list, and you delete the list once the materials are out.

**Passaround never sends email and never adds anyone to a mailing list.** It keeps the addresses people typed, for the one talk they typed them for, until you delete them. You send the materials yourself, from your own mail.

## What's here

| Folder | What it is |
|---|---|
| `web/` | The public form (`talk-form.html`, `talk.js`, `talk.css`) and the manager page (`talks.html`), where you create talks, show the QR code, read the list and delete it. |
| `web/shell/` | A small header, Google sign-in and stylesheet, so the manager page can stand on its own. |
| `api/` | The whole backend: one Python Lambda (`passaround.py`) and its tests. |
| `infra/` | A Terraform module for AWS: the Lambda, an HTTP API, three DynamoDB tables and a signing secret. Idle, it costs nothing. |
| `examples/aws/` | A ready-to-fill setup that uses the module. |

## Run your own

You need an AWS account, Terraform, Python 3.12, Node 20 or newer, and a Google Cloud OAuth client (type "Web application").

1. **Backend.** Copy `examples/aws/`, fill in `terraform.tfvars` from the example, then:
   ```sh
   bash api/build_layer.sh
   cd examples/aws && terraform init && terraform apply
   ```
   Keep Terraform's state private. It holds the secret that signs the form.
2. **Pages.** With the `api_endpoint` that Terraform printed:
   ```sh
   npm install
   PASSAROUND_API=https://… GOOGLE_CLIENT_ID=… node build.mjs
   ```
   Put `dist/` on any static host. Add that site to `cors_origins` and to the OAuth client's JavaScript origins.
3. Open `talks.html`, sign in, and make your first talk.

Only the Google accounts in `allowed_emails` can host talks. To let invited people host too, point `members_table_name` at a DynamoDB table of invites (see `api/passaround.py`).

## Limits that keep it safe

A talk's link ends in five random characters, so nobody can guess one. Each list has a cap and a closing date. The form carries a signed ticket and a hidden trap field, so bots get nowhere, and a repeat sign-up looks the same as a new one, so nobody can test whether an address is on a list. Emails are never logged.

## Using it inside another site

A site with its own header and sign-in can skip `build.mjs`. It fills in the `{{…}}` values in `web/` itself, and gives the manager page `window.authFetch`. Pin a release, for example `"passaround": "github:nickumia/passaround#v0.1.0"` in `package.json`, and use the module from the same tag: `source = "git::https://github.com/nickumia/passaround.git//infra?ref=v0.1.0"`. The module's `names` and `session` settings let an existing setup keep the names it already has.

## Releases

Every change that lands on `main` becomes a release once its tests pass (`.github/workflows/release.yml`). To jump to a new minor or major version, raise the version in `package.json`.

## License

MIT, © nickumia. Fork it, change it, run it.
