# DevelopmentCloud backend on Render Free

This service is only for DevelopmentCloud medicine-information API testing. It
must not be connected to the production Firebase project. The Render Blueprint is at the
repository root in `render.yaml`; it creates one free web service in Ohio and
does not create a database, persistent disk, worker, or paid resource.
It uses the existing Firestore default database in `nam5`; it does not create
or relocate Firebase resources.

## Deploy

1. In Render, create a Blueprint from the repository and select the root
   `render.yaml`. Confirm the service plan is **Free** before applying it. If
   Render requests a payment method, paid upgrade, or billing activation, stop;
   do not proceed. Do not add a payment method; monitor included usage and stop
   the service before any usage could incur a charge.
2. Create a dedicated Firebase service account in the
   `medicine-mate-dev-abutalha` project. Do not reuse a production service
   account. Grant only the permissions below.
3. In the Render service's environment settings, set the
   `FIREBASE_SERVICE_ACCOUNT_JSON` secret to the service-account JSON contents.
   Never add the JSON, private key, or credentials to the repository, a local
   Flutter define file, or logs. The backend rejects a key whose project does
   not match DevelopmentCloud.
4. Deploy the service and wait for `GET /health` to return `{"status":"ok"}`.
   The endpoint is a liveness check only; it does not verify Firebase
   credentials or Firestore access.
5. The Flutter medicine-information client currently supports only a local
Firebase Emulator backend. It does not connect to this Render service; no
Render URL or remote-backend build flag should be added to Flutter builds.

The service uses Render's assigned `PORT`, binds to `0.0.0.0`, and runs one
Uvicorn worker. `autoDeployTrigger: off` keeps deployment manual. The service
spins down after 15 minutes without traffic and can take about a minute to wake;
the DevelopmentCloud app uses a bounded request timeout for backend calls.
Free services have 750 instance hours per workspace per calendar month and an
ephemeral filesystem with no persistent disk. Included bandwidth and build
pipeline limits also apply. Without a payment method, exhausted included limits
suspend services/builds; do not rely on local state or add paid resources.

## Firebase IAM and data access

Use the service account only for the DevelopmentCloud project:

- Prefer a custom Firebase Authentication role containing only
  `firebaseauth.users.get`, needed for the Firebase user lookup performed by
  revoked-token verification. Firebase Authentication Viewer
  (`roles/firebaseauth.viewer`) is a broader fallback, not the minimum.
- Grant a custom Firestore role with `datastore.databases.get`,
  `datastore.entities.get`, `datastore.entities.list`,
  `datastore.entities.create`, `datastore.entities.update`, and
  `datastore.entities.delete`. Bind it only in the DevelopmentCloud project;
  where supported, add an IAM condition restricting access to the existing
  default database. Validate the condition against Firestore's resource
  attributes and the service's API calls before granting it. Firestore IAM
  cannot restrict this role to individual collections, and Admin SDK calls
  bypass Firestore Rules, so per-user/category protection remains the
  backend's responsibility. Do not grant project Owner/Editor or access to
  other projects.
- Ordinary App Check token verification validates signed tokens and does not
  consume them; no App Check Token Verifier role is required.
- The backend does not use Firebase Storage. Do not configure a bucket, grant
  Storage IAM permissions, create resources, or enable billing for this service.

Firestore Admin SDK calls bypass Firestore Security Rules, so the backend
validates identity and applies its own limits for every protected request. Keep
client rules owner-only.

## Security and operations

- Keep `FIREBASE_SERVICE_ACCOUNT_JSON` in Render's secret environment setting.
- Keep `MEDICINE_AI_ENABLED=false`; this Render Free deployment does not call
  paid AI providers.
- Leave `CORS_ALLOWED_ORIGINS` unset unless a specific HTTPS web origin is
  required. Flutter mobile requests do not use browser CORS.
- Do not add emulator host variables, production project IDs, Storage bucket
  settings, public health data, or sensitive tokens to deployment settings.
- Render Free services can sleep, have limited monthly instance hours, and
  provide no persistent disk. This deployment is for DevelopmentCloud testing,
  not an availability guarantee.

## Verification boundary

A successful deployment requires a live Render URL, successful health checks,
and authenticated DevelopmentCloud integration tests using a dedicated test
account and synthetic requests. Health alone does not establish Firebase
Authentication, App Check, Firestore quota storage, or medicine-information
endpoint behavior. Do not claim cloud verification until those tests have run
against the live service.
