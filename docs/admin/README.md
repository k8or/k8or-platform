# Administrator handbook

**Document version:** 1.12 · **Applies to:** v0.2 Phase 3 and later · **Owner:** Raj Mars Marni

How people sign in to Polyclave, and every procedure an administrator follows: enrolling a passkey, adding and removing administrators, recovering from a lockout, rotating the emergency password and reviewing the records. Read it once before you become an administrator, and keep it at hand.

Every change to how sign-in works is made in Git and reviewed in a pull request. The admin console is for people (accounts, group membership, credentials), not for settings.

## The access model

Everything is reached over the internet at `https://<name>.<your domain>`. Nothing needs a tunnel or `localhost`.

| Address | What it is | Who signs in, and how |
| --- | --- | --- |
| `https://council.<domain>` | The council: convene it, watch the seats, read decision records | People with the realm role `workspace-user`, through Keycloak |
| `https://chat.<domain>` | The research workspace (LibreChat) | People with the realm role `workspace-user` (groups `workspace-users` and `platform-admins`), through Keycloak |
| `https://auth.<domain>/realms/polyclave/account` | Your own account: password, passkeys, sessions | Every user |
| `https://auth.<domain>/admin/polyclave/console/` | The admin console for the polyclave realm | Members of `platform-admins` |
| `https://deploy.<domain>` | Argo CD, the deployment console (`argocd.<domain>` until Phase 6.2; that address now redirects) | Members of `platform-admins`, through Keycloak |
| `https://kube.<domain>` | Headlamp, the cluster console; sign-in at the Gateway before any page loads | Members of `platform-admins`, through Keycloak; each person acts as themselves |
| `https://app.<domain>/signed-out` | Where every app lands after signing out | Everyone |
| `https://auth.<domain>/realms/master`, `/admin/master` | Keycloak's own master realm | Nobody: the Gateway answers 404 |

Sign-in rules:

- **Platform admins** (group `platform-admins`): password, then a **passkey or security key**. Nothing else is accepted. A passkey cannot be phished: it only works on the real `auth.<domain>`.
- **Other users** (group `workspace-users`): password, then an authenticator code if they have set one up.
- **Lockout:** 5 wrong passwords lock the account, starting at 1 minute and growing to 15 minutes. It unlocks by itself.
- **Rate limits,** per visitor address, enforced by the Gateway before Keycloak sees the request: 20 sign-in form submissions a minute, 60 token requests a minute, 600 requests of any kind a minute. Past the limit the visitor gets `429 Too Many Requests` until the minute is up.
- **Sessions:** signed out after 30 minutes idle, and after 10 hours in any case. Access tokens last 5 minutes.
- **Records:** every sign-in, failed sign-in and admin change is recorded for 90 days.

These values live in `platform/charts/identity/values.yaml` (`sessions`, `rateLimits`, `events`) and in `platform/charts/identity/templates/realm-config.yaml`. To change one, change the file in a pull request.

### The master realm and the break-glass path

Keycloak keeps its own administrator in a separate realm called `master`. That account can do anything, so it is never reachable from the internet. It is used in one way only: from the admin server, with `62-keycloak-breakglass.sh`, which opens a shell inside the Keycloak pod. Every use is recorded, and the password is changed after every use. See [Break-glass](#break-glass).

The same account is used by the job that applies the realm from Git (`realm-config`), inside the cluster.

## Enroll your passkey or security key

Do this first, and do it with two keys on **different devices**: one you carry (your phone, or a security key on your keyring) and one you keep safe at home (a hardware key, or a passkey on another computer). A passkey saved in your password manager is one key, however many devices it syncs to. With only one, losing it means using break-glass.

1. Sign in at `https://auth.<domain>/realms/polyclave/account`.
2. Open **Account security → Signing in**.
3. Under **Two-factor authentication → Passkey**, choose **Set up Passkey** and follow your browser. A phone, a password manager's passkey or a hardware key all work. Give it a name you will recognize, such as `phone` or `yubikey-home`. (Keycloak 26.8 lists security keys under **Passkey**; the **Authenticator application** entry is not accepted for administrators.)
4. Repeat for your second key.
5. Sign out, and sign in again with each key to prove it works.

On a new install, the first sign-in asks you to register a passkey before you can continue: do steps 4 and 5 right after.

### Sign in with a passkey alone

Since Phase 6.2 the sign-in page offers **Sign in with a passkey** first. A passkey used this way proves who you are and that you are at your device (face, fingerprint or PIN), so no password and no second step are asked. The keys above are second-factor keys and do not work this way by themselves; add a passkey for signing in:

1. On `https://auth.<domain>/realms/polyclave/account`, **Account security → Signing in**.
2. Under **Passwordless → Passkey**, choose **Set up Passkey** and follow your browser. Use a device you carry (phone or laptop with a fingerprint or face sign-in, or a security key with a PIN).
3. Sign out (for example at `https://kube.<domain>/logout`), open any app, and choose **Sign in with a passkey**.

The password and second-factor path stays: signing in with a password still requires your passkey or security key as the second step. Lost passkey: as for a lost key below, delete it from the person's credentials.

## Addresses that do not exist

Any name under the domain without a route of its own (for example `jack.<domain>`) shows the Polyclave "not found" page, with a 404 status, through the wildcard DNS record `*.<domain>` (Phase 6.3). It never repeats what was typed and is not indexed. To publish a new address, add its route with the annotation `polyclave.com/dns: "true"` as usual: its own DNS record and route win over the wildcard. Two-level names (`a.b.<domain>`) are not covered by the certificate.

## The front door

The workspace and the deployment console never draw their own screen before sign-in: the Gateway sends a page request without the app's session cookie straight to sign-in (`platform/charts/workspace/templates/route.yaml`, `platform/charts/gateway/templates/consoles.yaml`). If an upgrade of either app renames its session cookie (`refreshToken`, `argocd.token`), its pages would loop through sign-in: update the cookie name there; `88-verify-smooth.sh` checks it.

## Signing out

Every app's sign-out ends the Keycloak session, so you are signed out everywhere, and lands on `https://app.<domain>/signed-out`. The cluster console has no sign-out button of its own: use `https://kube.<domain>/logout`.

## Add an administrator

The rule: **a person gets a second factor before they get admin rights.** Adding someone to `platform-admins` first would let anyone who learned their password register a passkey in their name.

1. In the admin console, **Users → Add user**. Fill in username, email, first and last name, and turn on **Email verified** (the cluster console needs it). Leave **Groups** empty.
2. **Credentials → Set password**: a long random password, **Temporary** on. Give it to them by a different channel from the username (for example, username by email, password read over a call).
3. Ask them to sign in at `https://auth.<domain>/realms/polyclave/account`, set their own password, and enroll **two** passkeys or security keys ([above](#enroll-your-passkey-or-security-key)).
4. Check **Users → them → Credentials**: you see a password and at least one `webauthn` credential. Confirm with them, by voice or video, that they just registered it.
5. **Groups → Join group → `platform-admins`.**
6. Record it in the change log of your team (who, when, why, who approved).

## Remove an administrator

Do all of this at once, when their access must end:

1. **Users → them → Groups**: leave `platform-admins`.
2. **Users → them → Sessions → Sign out** (ends every session now).
3. **Details → Enabled: off** if they should not sign in at all. Prefer disabling to deleting, so the records still name them.
4. If they ever held the break-glass password or the age key, [rotate the break-glass password](#rotate-the-break-glass-password) and follow `platform/secrets/README.md` for the age key.

## Someone lost a passkey

If they still have their second key, they sign in with it, open **Account security → Signing in**, and delete the lost one. Then they enroll a replacement.

If they have no working key, another administrator does this in the admin console:

1. Confirm it is really them, by voice or video.
2. **Users → them → Credentials**: delete the lost `webauthn` credential.
3. They sign in right away: after the password, Keycloak asks them to register a new passkey. Stay on the call until they have done it, because until then their password alone is enough to register one.

If **no** administrator can sign in, use break-glass.

## Break-glass

For emergencies only: every administrator locked out, every key lost, or a broken sign-in flow. It works from the admin server, through `kubectl`, and never through the internet.

```bash
cd ~/github/polyclave
bash scripts/do/62-keycloak-breakglass.sh          # asks for a reason, which is recorded
```

You get a `break-glass>` shell inside the Keycloak pod, with `kcadm.sh` signed in to the master realm. It prints the common fixes; for example, to let an administrator register a new passkey:

```bash
kcadm.sh get users -r polyclave -q username=<name> --fields id,username,enabled
kcadm.sh get users/<id>/credentials -r polyclave
kcadm.sh delete users/<id>/credentials/<credential-id> -r polyclave
kcadm.sh delete attack-detection/brute-force/users/<id> -r polyclave   # if the account is locked
```

Then have them sign in at once and register a new key, as in [Someone lost a passkey](#someone-lost-a-passkey). Type `exit` to leave.

If the sign-in flow itself is broken, fix it in Git (it lives in `realm-config.yaml`) and push. As a stopgap, this puts the realm back on Keycloak's built-in sign-in until the next sync:

```bash
kcadm.sh update realms/polyclave -s browserFlow=browser
```

### Rotate the break-glass password

Required after every use, and whenever someone who held it leaves:

```bash
bash scripts/do/62-keycloak-breakglass.sh rotate   # CHANGES Keycloak and the encrypted secret file
git add platform/secrets/do/keycloak.sops.yaml
git commit -m "Rotate Keycloak bootstrap admin password"
git push
```

The script sets the new password in Keycloak and writes it, encrypted, to Git, so the cluster secret matches after the push. Nobody needs to see it.

### What is recorded

`~/.polyclave/logs/breakglass.log` on the admin server: the date, the server user, the reason, when the shell closed, and each rotation. The script does not record the password and turns off the normal run log while it runs. Keycloak's admin events record every change made in the shell.

## Review the records

Once a month, and after any break-glass use:

1. In the admin console, **Events → User events**: look for `LOGIN_ERROR` bursts, sign-ins at odd hours or from unexpected places, and `UPDATE_CREDENTIAL` or `REMOVE_CREDENTIAL` that nobody asked for.
2. **Events → Admin events**: every change made in the console or by break-glass. Each should match a request you know about.
3. **Groups → `platform-admins` → Members**: everyone listed should still need it.
4. `cat ~/.polyclave/logs/breakglass.log` on the admin server: every entry should have a matching rotation.

The rate limits and lockout are also visible from outside: `bash scripts/do/70-verify-identity.sh` checks them.

## First administrator on a new install

On a new install, `platform/charts/identity/values.yaml` (`admin`) names the first administrator, who is created once with a random one-time password:

```bash
bash scripts/do/62-keycloak-breakglass.sh first-password   # READ-ONLY; recorded
```

Sign in at `https://deploy.<domain>`; it goes straight to the Polyclave sign-in page. Keycloak asks for your own password, then for your passkey. Enroll your second key right after. The one-time password stops working once you have set your own.

If your account page shows **Something went wrong** and the browser console shows `401` for `/account/`, the account lacks the realm's default roles. In the admin console: **Users → them → Role mapping → Assign role → `default-roles-polyclave`**. (The first administrator gets it from Git.)

## Cluster console

`https://kube.<domain>` is Headlamp, a view of everything in the cluster: nodes, workloads, logs, events. Since Phase 6.2 the Gateway signs you in before any page of the console loads (Keycloak client `cluster-console`, `platform/charts/cluster-console`) and hands the console your sign-in; there is no **Sign In** step and nothing of the console is visible signed out. It shows the Polyclave logo and colors (a small console plugin in the same chart). Sign out at `https://kube.<domain>/logout`.

How it works, so you can reason about access:

- Headlamp holds no rights of its own. It passes your Keycloak sign-in (the ID token the Gateway hands it) to the cluster, and the cluster decides. The token names the audience `kubernetes`, the client the cluster trusts.
- The cluster trusts Keycloak through DigitalOcean cluster sign-in (`PC_CLUSTER_SSO=on`, applied by OpenTofu). It reads two things from your sign-in: your **email** (your name in the cluster) and **team_role**, a list of your realm roles. Each role becomes a group `do-role-name:<role>`.
- `do-role-name:platform-admin` is bound to `cluster-admin` (`platform/charts/identity/templates/cluster-access.yaml`). Anyone else who signs in can see nothing.
- The email must be marked verified in Keycloak, or the cluster refuses the sign-in. When you add a person, turn on **Email verified**.
- Never create realm roles named after DigitalOcean's own team roles (`Owner`, `Member`, `Biller`, `Modifier`, `Resource Viewer`): DigitalOcean grants those groups rights in the cluster by itself.
- The admin server's `kubectl` and every script keep using DigitalOcean token sign-in. Cluster sign-in through Keycloak is an addition, never required.

To give someone read-only access later, create a realm role (for example `cluster-viewer`), bind `do-role-name:cluster-viewer` to the `view` ClusterRole in `cluster-access.yaml` through a pull request, and give them the role.

If Headlamp says you are not allowed to see anything: check that your email is verified, that you are in `platform-admins`, and that `bash scripts/do/70-verify-identity.sh` shows "the cluster trusts Keycloak".

## Model gateway

The gateway (LiteLLM) is the only way anything on the platform reaches a model. It has no public address: apps inside the cluster call `http://litellm.models.svc:4000/v1`, and administrators use `scripts/do/80-gateway.sh` on the admin server, which talks to it through `kubectl`.

| Task | Command |
| --- | --- |
| Models and this month's spend | `bash scripts/do/80-gateway.sh status` |
| Ask one model a question | `bash scripts/do/80-gateway.sh ask claude-opus-5.5 "..."` (costs a few cents at most) |
| List the apps' keys and their spend | `bash scripts/do/80-gateway.sh keys` |
| Give a new app a key with its own monthly budget | `bash scripts/do/80-gateway.sh key NAME 50` |
| Take a key away | `bash scripts/do/80-gateway.sh revoke NAME` |

The keys of the workspace (`librechat`), the council service (`council`) and the catalog service (`catalog`, which only reads the model list) are the exception: each is generated by `61-write-secrets.sh`, kept only in that app's encrypted secret, and registered by `82-gateway-keys.sh`, never shown. Their monthly limits are `appKeys` in `platform/charts/models/values.yaml`.

Rules:

- **Each app gets its own key** with its own monthly budget. Never give an app the master key; it lives only in the encrypted secret `litellm-env` and inside the gateway's pod.
- **The platform budget** (`budget` in `platform/charts/models/values.yaml`) caps all spending together each month. Once it is reached, the gateway refuses requests until the next month or until the budget is raised in a pull request.
- **No prompt text is kept.** The gateway records who spent what on which model, never the questions or answers.
- **Provider keys** (DigitalOcean inference, Gemini) are in `~/.polyclave/do.env` on the admin server and, encrypted, in Git. To replace one: change it in `do.env`, run `61-write-secrets.sh`, commit, push; the gateway restarts with it. Then delete the old key in the provider's console.
- **If a key leaks:** revoke it (`80-gateway.sh revoke NAME`), check `80-gateway.sh keys` for its spend, and give the app a new one.
- **Prices:** the gateway counts spend from the prices in `values.yaml`. When a provider changes a price, change it there too. Check each provider's own bill monthly against `80-gateway.sh status`. The catalog reads the same prices, makers and data terms from the gateway every 10 minutes, so estimates follow the change.

## Public website

The website at `https://<domain>` is deployed by Argo CD from the private repository `polyclave/polyclave-website` ([ADR 0025](../../adr/0025-public-website-on-the-platform.md)). To publish a change, push to its main branch; Argo CD deploys it within about three minutes (`kubectl -n argocd get application website` shows the revision). To go back, revert the commit and push.

- **The read-only key** Argo CD uses for that repository is `~/.polyclave/website-deploy-key` on the admin server and, encrypted, `platform/secrets/do/argocd-repo-website.sops.yaml`. It can read the website repository and nothing else. If it leaks: delete it under the repository's Settings, Deploy keys, remove the two key files, run `67-website-repo-key.sh`, commit, push, deploy.
- **DNS:** `<domain>` itself is set by `68-website-dns.sh` (`--check` only reports); `www` has no record of its own. Before changing anything, the script saves the zone's records in `~/.polyclave/dns-<domain>-<time>.json`.
- **Check it:** `bash scripts/do/94-verify-website.sh --dns`.

## Workspace

The research workspace is LibreChat at `https://chat.<domain>`, installed from its official chart. Its settings are in `platform/values/librechat.yaml`; its public route and request limits in `platform/charts/workspace`.

How it is protected:

- **Sign-in only through Keycloak.** LibreChat's own passwords, sign-up and password reset are off. Keycloak's rules apply: platform admins use a passkey, other people a password and, if they set one up, an authenticator code.
- **Only people with the realm role `workspace-user`** get in. Everyone else is turned away after signing in. Platform admins have the role and are LibreChat administrators (the realm role `platform-admin`).
- **Models only through the gateway,** with the workspace's own key: the seven council seats and the clerk, and at most its `maxUsd` a month (`appKeys` in `platform/charts/models/values.yaml`), inside the platform's budget. The Council endpoint goes to the council service, which has its own key.
- **Conversations stay in the workspace.** Share links are off. Conversations are stored in the managed MongoDB `<name>-mongo`, on the private network, reachable only from the cluster, over TLS, with the database's certificate verified (never skipped). DigitalOcean backs it up daily.
- **Request limits** per visitor address, at the Gateway: 20 a minute to start or finish a sign-in, 600 a minute of any kind. LibreChat's own message limits apply on top.

| Task | How |
| --- | --- |
| Let someone use the workspace | Admin console: **Users → Add user** (email verified, temporary password, as in [Add an administrator](#add-an-administrator) steps 1 and 2), then **Groups → Join group → `workspace-users`**. They sign in at `https://chat.<domain>`. |
| Stop someone using it | **Users → them → Groups**: leave `workspace-users`; then **Sessions → Sign out**. LibreChat refuses them at their next sign-in, within 5 minutes at most (the access token's life). |
| See the workspace's spend | `bash scripts/do/80-gateway.sh keys` (the key `librechat`) |
| Change its monthly limit or the seats it may use | Edit `appKeys` or the models in `platform/charts/models/values.yaml`, and the list in `platform/values/librechat.yaml`, in a pull request; after deploying, run `bash scripts/do/82-gateway-keys.sh` |
| Check it | `bash scripts/do/83-verify-workspace.sh` (READ-ONLY; counts only, never names or conversation text) |

If the workspace's gateway key leaks: `80-gateway.sh revoke librechat`, then `ROTATE=librechat-credentials-env.POLYCLAVE_GATEWAY_KEY bash scripts/do/61-write-secrets.sh`, commit, push, deploy, and run `82-gateway-keys.sh`.

Never rotate `CREDS_KEY` or `CREDS_IV`: LibreChat encrypts stored credentials with them. Rotating `JWT_SECRET` or `JWT_REFRESH_SECRET` signs everyone out of the workspace.

## Council

The council service sends one brief to all seven seats at once, each answering from its role, then the clerk sums up. In the workspace it is the **Council** endpoint, where new chats open. It runs in namespace `council` with no public address ([ADR 0017](../../adr/0017-council-service.md)).

- **Roles, the clerk's instructions and limits** are in `platform/charts/council/files/council.yaml`. Change them in a pull request; the service restarts with the new file when it is deployed.
- **Decision records:** every run is kept in the `council` database on the managed PostgreSQL (table `council_runs`): the brief, each seat's answer with model, tokens, cost and time, and the summary. The service's logs hold ids, counts, costs and timings only.
- **Keys:** the workspace presents `COUNCIL_API_KEY` (in both apps' secrets); the council calls the gateway with its own key `council` (`appKeys` in `platform/charts/models/values.yaml`).
- **Confidential material** may go only to seats whose provider keeps nothing (`dataTerms: zero-retention`, [ADR 0016](../../adr/0016-provider-data-terms.md)). The general council uses all seven seats, so put confidential material only in a folder with **Zero-retention seats only** ticked ([Folders](#folders)).

| Task | How |
| --- | --- |
| See recent runs and their cost | `bash scripts/do/85-council-runs.sh` (when, status, seats answered, cost, time; never the text) |
| See the council's spend this month | `bash scripts/do/80-gateway.sh keys` (the key `council`) |
| Change a seat's role or the limits | Edit `platform/charts/council/files/council.yaml` in a pull request, deploy |
| Publish a change to the service | Change `apps/council`, bump `apps/council/VERSION` and the image tag in `platform/charts/council/values.yaml`, push; CI tests, builds and publishes it |
| Check it | `bash scripts/do/84-verify-council.sh` (one test run, about 10 to 20 cents) |

If the council key leaks: `ROTATE=council-env.COUNCIL_API_KEY bash scripts/do/61-write-secrets.sh`, commit, push, deploy (both apps get the new key). For its gateway key: `80-gateway.sh revoke council`, then `ROTATE=council-env.GATEWAY_KEY` the same way, deploy, and run `82-gateway-keys.sh`.

## Catalog and budget

The catalog service (`apps/catalog`, Phase 7.1, [ADR 0022](../../adr/0022-service-boundaries.md)) knows the models a council can use and what each costs and keeps, learns how long each model's answers typically are and take, estimates a council before it is convened, and keeps the month's budget. Namespace `catalog`, no public address, its own database `catalog`.

- **Models** come from the gateway (`platform/charts/models/values.yaml`: `maker`, `usdPerMillion`, `dataTerms`). To add or change a model, change that file; nothing else.
- **Budget:** the council's monthly limit is `budgetUsd` in `platform/charts/catalog/values.yaml`, the same figure as the council key's `maxUsd` in the models chart (change both together). A run whose typical cost is more than is left this month is refused before it starts (HTTP 402, with the figures); the gateway's own limit still stops spending in any case. The month is the calendar month (UTC).
- **What it learns:** after each run the council reports its cost and, for each answer, the model, tokens and seconds. Never text. A run missed while the catalog was down is reported within five minutes.
- **If the catalog is down:** runs with the default models still go ahead (the gateway's limit applies); estimates are not shown; a brief with other picked models is refused until it is back.
- **Scenarios** (Phase 7.1, [ADR 0023](../../adr/0023-scenarios-and-calls.md)): One model, Draft and check, Focused council and Full council (with round 2). Their prompts are in `platform/charts/council/files/council.yaml` (`scenarios`); change them there, in a pull request. On each record the person who convened it accepts, rejects or edits each scored point and writes the final decision; nobody else can. Saved councils are kept by the library (table `councils`), private to each person, up to 20 each; a saved council naming a model that has since been removed from the models chart is refused when used, with the reason, and the person picks another model. Check: `bash scripts/do/92-verify-scenarios.sh` (three short runs, a few cents).
- **Each person's look** (Phase 7.2, [ADR 0024](../../adr/0024-each-persons-look.md)): density (compact, the default, or comfortable) and theme (light, the default, dark, or system), changed by each person in the account menu and kept by the library (table `preferences`). Nothing to administer: there is no setting for everyone, and no administrator changes another person's look. Check: `bash scripts/do/93-verify-look.sh` (no model, no cost).
- **Picking models** (Phase 7.1): on the brief page each person can turn seats off and pick the model in each seat and the clerk's from the catalog's list. Folder rules still hold: roles a folder leaves out stay off, and in a zero-retention folder only models whose provider keeps nothing can be picked. Each record names the models that answered. To offer a model, add it to the models chart; to stop offering one, remove it there (old records keep its name).

| Task | How |
| --- | --- |
| Check it | `bash scripts/do/91-verify-catalog.sh` (calls no model, costs nothing) |
| Raise the council's monthly budget | `maxUsd` of `council` in `platform/charts/models/values.yaml` and `budgetUsd` in `platform/charts/catalog/values.yaml`, in one pull request; deploy; `82-gateway-keys.sh` |
| The catalog lists no models | Its gateway key is not registered yet: `bash scripts/do/82-gateway-keys.sh`, then `91-verify-catalog.sh` (it asks the catalog to read the list again) |

## Council front end

The council's own web app at `https://council.<domain>` (`apps/council-web`, [ADR 0018](../../adr/0018-council-front-end.md)). Who may sign in is the same as for the workspace: the realm role `workspace-user`. A sign-in lasts 8 hours (`sessionHours` in `platform/charts/council-web/values.yaml`); signing out also ends the Keycloak session.

- **What people see:** every member sees Unfiled records and shared folders; a private folder and its records only its owner sees ([Folders](#folders)). Records cannot be deleted from the front end; they can be archived and restored.
- **Keys:** the front end holds the council key (`COUNCIL_API_KEY`, the same as the workspace's) and its own Keycloak client secret, both in `council-web-env`; the browser holds only a signed session cookie.
- **Limits:** 20 sign-in requests and 600 requests a minute per visitor, at the Gateway; the council's own limits (two runs at once, monthly key limit) apply behind it.

| Task | How |
| --- | --- |
| Let someone use it | The same as the workspace: group `workspace-users` ([Workspace](#workspace)) |
| Sign everyone out of the front end | `ROTATE=council-web-env.SESSION_SECRET bash scripts/do/61-write-secrets.sh`, commit, push, deploy |
| Publish a change to it | Change `apps/council-web`, bump `apps/council-web/VERSION` and the image tag in `platform/charts/council-web/values.yaml`, push; CI tests, builds and publishes it |
| Check it | `bash scripts/do/86-verify-council-web.sh` |

## Folders

Decision records live in folders (Phase 7.0, [ADR 0021](../../adr/0021-folders.md)), kept by the library service in its own database since Phase 7.1 ([ADR 0022](../../adr/0022-service-boundaries.md)). People make and manage their own folders at `https://council.<domain>`; the administrator's part is knowing what the rules mean.

- **Private or shared.** A private folder, and everything in it, is seen only by its owner, administrators included: there is no "see everything" role in the front end. Shared folders and Unfiled records are seen by every member.
- **Seat rules.** A folder can allow only some seats, or **zero-retention seats only** (seats with `keeps: nothing` in `council.yaml`). Folders inside inherit the rules and can only narrow them. The council service enforces this for every brief convened in the folder and for follow-ups, and each record keeps a copy of the rules that applied. If you change a seat's `keeps` in `council.yaml`, the next run in every zero-retention folder follows the new value.
- **Confidential.** Only the folder's owner files records in it (or below it), moves them out or makes folders inside it.
- **Archive.** Archiving hides a folder or record; nothing is deleted. The owner restores archived folders from **Archive**.
- **Scripts.** `84`, `85` and `86` see counts, costs and times of records, never their text; `89` checks the rules with a test identity (`web:pc-exit-test`) whose private test folders no person sees.

| Task | How |
| --- | --- |
| Check folders and their rules | `bash scripts/do/89-verify-folders.sh` (one one-seat test run, about a cent) |
| Someone left and owned private folders | Their records stay, unseen; the folders' rows are in the library database, table `folders` (owner `web:<username>`). Giving them to someone else is a database change, done in a pull request with a migration note |
| Lists look empty after an upgrade | Records the library has not been told about are shown nowhere. Run `bash scripts/do/66-move-folders-to-library.sh` (safe to run again); new records missed while the library restarted are filed within five minutes |
| The library is down | Briefs in folders are refused until it is back; briefs to Unfiled still run. `kubectl -n library get pods`, `kubectl -n library logs deploy/library` |

## Changing the sign-in settings

The realm is applied from `realm-config.yaml` after every Argo CD sync, by the job `realm-config` in the `keycloak` namespace. A setting changed in the admin console that is also in that file is put back at the next sync. To change sign-in:

1. Edit `platform/charts/identity/values.yaml` or `templates/realm-config.yaml` on a branch.
2. Deploy the branch and run `70-verify-identity.sh`; check the job: `kubectl -n keycloak logs job/realm-config`.
3. Pull request, review, merge.

Accounts, group membership and credentials are not in the file (apart from the first administrator's account), so the console is the place for those.

## Document history

| Version | Date | Change |
| --- | --- | --- |
| 1.0 | 2026-12 | First version: passkeys for admins, break-glass, rate limits, records. |
| 1.1 | 2026-12 | If the account page shows "Something went wrong" (401), the user lacks the realm's default roles. |
| 1.2 | 2026-12 | Keys are enrolled under **Passkey** (Keycloak 26.8 wording); a second key should be a different device. |
| 1.3 | 2026-12 | Cluster console (Headlamp at `kube.<domain>`) and cluster sign-in through Keycloak. |
| 1.4 | 2026-12 | Model gateway: commands, app keys and budgets, provider keys. |
| 1.5 | 2026-12 | Workspace (LibreChat at `chat.<domain>`): who may use it, the group `workspace-users`, its gateway key, its database. |
| 1.6 | 2026-12 | Council service: roles, decision records, keys, confidential material; app keys registered by `82-gateway-keys.sh`. |
| 1.7 | 2026-12 | Council front end at `council.<domain>`: who may sign in, sessions, keys, limits. |
| 1.8 | 2026-12 | Phase 6.2: the deployment console moved to `deploy.<domain>`; signing in with a passkey alone; signing out everywhere to `app.<domain>/signed-out`; the cluster console's sign-in at the Gateway and its Polyclave look. |
| 1.9 | 2026-12 | Phase 6.3: addresses that do not exist (the wildcard record and the not-found page); the front door's session-cookie check. |
| 1.10 | 2026-12 | Phase 7.0: folders, tags and archive for decision records; who sees what; seat rules and zero-retention folders. |
| 1.11 | 2026-12 | Phase 7.1 step 1: folders kept by the library service in its own database; empty lists after an upgrade; the library down. |
| 1.15 | 2026-12 | Phase 7.1 step 3b-2: saved councils and the default council. |
| 1.14 | 2026-12 | Phase 7.1 step 3b-1: scenarios, scored points, the person's call and the final decision; test 92. |
| 1.13 | 2026-12 | Phase 7.1 step 3a: picking seats and models on the brief page, the estimate and the budget there, the account menu. |
| 1.12 | 2026-12 | Phase 7.1 step 2: the catalog service, models and prices from the gateway, the council's monthly budget checked before a run, the catalog's gateway key. |
