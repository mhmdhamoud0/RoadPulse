# Switching things on, and releasing

Everything here is optional until you publish the app. Do it first on the **test** project, then on the real one.

| | Test project | Real project |
|---|---|---|
| Name in Supabase | RoadPulse Test | RoadPulse |
| Keys file (git-ignored) | `keys.test.json` | `keys.json` |

Run the app with `flutter run --dart-define-from-file=keys.test.json` while developing.

A new project needs three things: the migrations, **anonymous sign-ins** (Authentication → Sign In / Providers), and, for notifications, its own address:

```sql
insert into private.settings values ('project_url', 'https://<ref>.supabase.co');
```

## 1. CAPTCHA

1. In the Cloudflare dashboard, create a **Turnstile** widget. Add two hostnames: your Supabase address without `https://` (for example `abcd.supabase.co`) for the phone app, and `localhost` for the browser version on your computer. If you put the web version online, add that address too.
2. Put the **site key** in `keys.json` as `TURNSTILE_SITE_KEY`, then build the web version again and install the new build on your phone.
3. Only then, in Supabase under Authentication → Attack Protection, turn on CAPTCHA, choose Turnstile and paste the **secret key**.

From step 3 on, older builds can no longer create accounts.

To try the check without a Cloudflare account, use Cloudflare's public test key `1x00000000000000000000AA`, which always passes.

## 2. Email accounts

This is on (`EMAIL_LOGIN` in `keys.json`), but Supabase's own mail service only sends to members of your Supabase team, and only a few emails an hour. For everyone else:

1. Create an account at an email service that supports SMTP (Resend, Brevo, …).
2. Enter its details in Supabase under Authentication → SMTP.
3. Better for phones: in Authentication → Email Templates, let **Change email address** and **Magic link** contain a code: `Your RoadPulse code: {{ .Token }}`. Without this, the email has a link. In the browser you open it; on a phone you copy it into the app.
4. If you put the web version online, add its address under Authentication → URL Configuration, so the link leads back to it.

**Check:** add your email under Road log → Your data, uninstall, install again, and sign in with the same address.

## 3. Traffic notifications

The browser version needs no setup: turn on the bell in Alerts and allow notifications. The browser must be running, but the page may be closed. Phones need Firebase:

1. In the [Firebase console](https://console.firebase.google.com), create a project and add an Android app with the package name `com.mhmdhamoud0.roadpulse`.
2. Save the `google-services.json` it gives you in `android/app/` (git-ignored).
3. Under Project settings → Service accounts, generate a private key. It is **secret**: never put it in the app or in Git.
4. In Supabase, under Edge Functions → Secrets, add `FIREBASE_SERVICE_ACCOUNT` with the whole content of that file. Then delete the file.

**Check:** turn on the bell in Alerts, close the app, and confirm a traffic report near you from two other phones.

If nothing arrives, look at Edge Functions → notify-traffic → Logs.

## 4. Signing the app

App stores only accept updates signed with the same key. **If you lose it, you can't update the app**, so keep a copy somewhere safe, outside this computer.

1. Create the key. It asks you to choose a password:
   ```powershell
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v -keystore "$HOME\roadpulse-upload.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create `android/key.properties` (git-ignored), with `/` in the path:
   ```properties
   storeFile=C:/Users/<you>/roadpulse-upload.jks
   storePassword=<password>
   keyAlias=upload
   keyPassword=<password>
   ```
3. Build with `flutter build appbundle --dart-define-from-file=keys.json`.

## 5. Backups

Free Supabase projects have no automatic backups. To save all accounts, records and votes:

1. In Supabase, click **Connect** and copy the *Session pooler* address. Under Database Settings → SSL, download the certificate.
2. In the `supabase` folder:
   ```powershell
   $env:DATABASE_URL = "postgresql://..."
   $env:DATABASE_CA = "prod-ca-2021.crt"
   node backup.mjs save
   ```

The file contains positions and email addresses. Keep it private.

**Check once:** `node backup.mjs restore backups/<file>.json` against a new, empty project that has the migrations.

## 6. Before publishing

- [ ] CAPTCHA is on.
- [ ] A backup was made, and restored once.
- [ ] Two phones: one reports, the other sees it, votes, and cannot edit it.
- [ ] Database → Security Advisor shows only the expected notices below.
- [ ] You looked at the logs (Logs → Postgres and Edge Functions) and at Usage in the organization settings.
- [ ] There is a privacy policy: the app stores positions, and stores ask for one.

### Expected Security Advisor notices

| Notice | Why it is fine |
|---|---|
| RLS enabled, no policy (`private.*`) | Intended: apps may not read these tables at all |
| Signed-in users can run `nearby_incidents`, `vote_on_incident`, `delete_my_account`, `save_web_push`, `delete_web_push` | These are the app's entrances. They check the user and their input themselves |
| Anonymous access policies | Accounts are anonymous by design, and only see their own rows |
| `distance_m` has a mutable search path | Only uses built-in maths. Fixing the path makes the nearby search about two thirds slower |
| Leaked password protection is off | The app has no passwords |
